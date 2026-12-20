param([switch]$Eks)

# O Kustomize do EKS usa a base local, mas substitui o Secret.
$folders = if ($Eks) { 'k8s/config', 'k8s-eks' } else { 'docker-compose', 'k8s/config' }
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
foreach ($folder in $folders) {
    $path = Join-Path $root "$folder/.env"
    if (Test-Path -LiteralPath $path) {
        Write-Host "Mantido $folder/.env"
        continue
    }

    $template = if ($folder -eq 'k8s-eks') { "$root/k8s/config/.env.example" } else { "$path.example" }
    $lines = Get-Content -LiteralPath $template | ForEach-Object {
        if ($_ -match '^(\w+_PASSWORD)=GENERATE$') {
            $bytes = [byte[]]::new(24)
            $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
            try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
            "$($Matches[1])=$([BitConverter]::ToString($bytes).Replace('-', ''))"
        } else {
            $_
        }
    }
    [System.IO.File]::WriteAllLines($path, [string[]]$lines, [System.Text.UTF8Encoding]::new($false))
    Write-Host "Criado $folder/.env"
}
