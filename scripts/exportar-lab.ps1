#requires -Version 7.4
param([Parameter(Mandatory)][ValidatePattern('^fcg-lab-[a-z][a-z0-9-]{1,14}$')][string]$Prefixo)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    $tf = '-chdir=terraform/environments/dev'
    if ((terraform $tf workspace show) -cne $Prefixo) { throw 'Workspace incorreto.' }
    $json = terraform $tf output -json messaging
    $config = $json | ConvertFrom-Json
    if ($config.prefix -cne $Prefixo -or $config.environment -cne 'lab') { throw 'Estado incorreto.' }
    if ((aws sts get-caller-identity --query Account --output text --region $config.region) -ne $config.accountId) {
        throw 'A sessão está em outra conta.'
    }
    New-Item -ItemType Directory -Force -Path .lab | Out-Null
    $json | Set-Content .lab/messaging.json -Encoding utf8NoBOM
    $policies = terraform $tf output -json policies | ConvertFrom-Json
    $policies.users | Set-Content .lab/users.json -Encoding utf8NoBOM
    Write-Host "Configuração atualizada para $Prefixo em $($config.region). Lambda habilitada = $($config.probeEnabled)"
} finally {
    Pop-Location
}
