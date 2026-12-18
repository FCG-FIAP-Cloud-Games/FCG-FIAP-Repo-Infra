# Gera credenciais diferentes por ambiente. Preserva arquivos e volumes existentes.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
foreach ($folder in 'docker-compose', 'k8s/config') {
    $path = Join-Path $root "$folder/.env"
    if (Test-Path -LiteralPath $path) {
        Write-Host "Mantido $folder/.env"
        continue
    }

    $lines = Get-Content -LiteralPath "$path.example" | ForEach-Object {
        if ($_ -match '^(\w+_PASSWORD)=GENERATE$') {
            "$($Matches[1])=$([guid]::NewGuid().ToString('N'))"
        } else {
            $_
        }
    }
    [System.IO.File]::WriteAllLines($path, [string[]]$lines, [System.Text.UTF8Encoding]::new($false))
    Write-Host "Criado $folder/.env"
}
