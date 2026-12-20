#requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^fcg-lab-[a-z][a-z0-9-]{1,14}$')][string]$Prefixo,
    [ValidateSet('console', 'lambda', 'recuperar', 'status')][string]$Etapa = 'console',
    [string]$Configuracao = '.lab/messaging.json'
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$root = Split-Path -Parent $PSScriptRoot
$client = Join-Path $root 'tools/FCG.Messaging.TestClient/bin/Release/net10.0/FCG.Messaging.TestClient.dll'
$config = Get-Content -LiteralPath $Configuracao -Raw | ConvertFrom-Json
if ($config.prefix -cne $Prefixo -or $config.environment -cne 'lab') { throw 'Confira o prefixo e o ambiente.' }
if ($Etapa -eq 'console' -and $config.probeEnabled) { throw 'Desative a Lambda e atualize o JSON.' }
if ($Etapa -in 'lambda', 'recuperar' -and !$config.probeEnabled) { throw 'Habilite o gatilho e atualize o JSON.' }
if (!(Test-Path $client)) { throw 'Execute scripts/validar.ps1 antes do teste.' }

function Invoke-Mensagem {
    $lines = dotnet $client $Configuracao $Prefixo @args
    $lines | Write-Host
    return $lines
}

function New-Evento([string]$Modelo) {
    $body = Get-Content (Join-Path $root "events/v1/$Modelo.json") -Raw | ConvertFrom-Json
    $body.EventId = [guid]::NewGuid().ToString()
    $body.OccurredAt = [DateTime]::UtcNow.ToString('o')
    if ($Modelo -in 'pedido', 'aprovado') {
        $body.CorrelationId = $correlation
        $body.OrderId = $order
    } else {
        $body.CorrelationId = [guid]::NewGuid().ToString()
    }
    $file = Join-Path $run "$Modelo-$($body.EventId).json"
    $body | ConvertTo-Json | Set-Content $file -Encoding utf8NoBOM
    return @{ File = $file; Id = $body.EventId }
}

function Confirm-Entrega($Fila, $Evento, $Resultado = 'Processado') {
    $lines = Invoke-Mensagem receive $Fila $Evento.Id
    if (!($lines -match "^$Resultado ")) { throw "Esperava $Resultado em $Fila." }
}

$null = Invoke-Mensagem status
if ($Etapa -eq 'status') { return }
$run = Join-Path $root ".lab/$($config.accountId)/$($config.region)/$Prefixo"
New-Item -ItemType Directory -Force -Path $run | Out-Null
$pending = Join-Path $run 'falha-lambda.txt'
$correlation = [guid]::NewGuid().ToString()
$order = [guid]::NewGuid().ToString()
$catalog = 'catalog-payment-processed'
$notifications = 'notifications-payment-processed'

if ($Etapa -eq 'recuperar') {
    $id = (Get-Content $pending -Raw).Trim()
    $null = Invoke-Mensagem replay $notifications $id
    Move-Item -LiteralPath $pending -Destination (Join-Path $run "reenviado-$id.txt")
    Write-Host "Procure Processado e EventId=$id no CloudWatch."
} elseif ($Etapa -eq 'lambda') {
    if (Test-Path $pending) { throw 'Recupere a falha anterior antes de repetir.' }
    $direct = New-Evento aprovado
    $null = Invoke-Mensagem direct $notifications $direct.File
    $payment = New-Evento recusado
    $null = Invoke-Mensagem publish PaymentProcessedEvent $payment.File
    Confirm-Entrega $catalog $payment
    $failure = New-Evento aprovado
    $null = Invoke-Mensagem direct $notifications $failure.File fail
    $failure.Id | Set-Content -LiteralPath $pending
    Write-Host "CloudWatch | direto $($direct.Id) | via SNS $($payment.Id) | falha $($failure.Id)"
} else {
    $user = New-Evento cadastro
    $null = Invoke-Mensagem publish UserCreatedEvent $user.File
    Confirm-Entrega 'notifications-user-created' $user
    $purchase = New-Evento pedido
    $null = Invoke-Mensagem publish OrderPlacedEvent $purchase.File
    Confirm-Entrega 'payments-order-placed' $purchase

    $payment = New-Evento aprovado
    $null = Invoke-Mensagem publish PaymentProcessedEvent $payment.File
    Confirm-Entrega $catalog $payment
    Write-Host 'Catalog já confirmou. A cópia de Notifications ainda aguarda leitura.'
    $null = Invoke-Mensagem status
    Confirm-Entrega $notifications $payment
    $null = Invoke-Mensagem publish PaymentProcessedEvent $payment.File
    Confirm-Entrega $catalog $payment Duplicado
    Confirm-Entrega $notifications $payment Duplicado
    $rejected = New-Evento recusado
    $null = Invoke-Mensagem publish PaymentProcessedEvent $rejected.File
    Confirm-Entrega $catalog $rejected
    Confirm-Entrega $notifications $rejected

    $failure = New-Evento cadastro
    $queue = 'notifications-user-created'
    $null = Invoke-Mensagem direct $queue $failure.File
    $null = Invoke-Mensagem fail-to-dlq $queue $failure.Id
    $null = Invoke-Mensagem status
    $null = Invoke-Mensagem replay $queue $failure.Id
    Confirm-Entrega $queue $failure
}
$null = Invoke-Mensagem status
