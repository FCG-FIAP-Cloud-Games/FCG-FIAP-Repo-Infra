$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$lab = Join-Path $root '.lab'
$build = Join-Path $lab ('build-' + [guid]::NewGuid().ToString('N'))
$project = Join-Path $root 'tools/FCG.QueueProbe/FCG.QueueProbe.csproj'
$zip = Join-Path $lab 'queue-probe.zip'

dotnet restore $project --locked-mode
if ($LASTEXITCODE) { throw 'Falha ao restaurar a Lambda.' }
dotnet publish $project -c Release --no-restore -o $build --self-contained false -p:UseAppHost=false
if ($LASTEXITCODE) { throw 'Falha ao publicar a Lambda.' }

# As DLLs precisam ficar na raiz do ZIP usado pelo runtime gerenciado.
Compress-Archive -Path (Join-Path $build '*') -DestinationPath $zip -Force
if ((Split-Path -Parent $build) -eq $lab -and (Split-Path -Leaf $build) -match '^build-[0-9a-f]{32}$') {
    Remove-Item -LiteralPath $build -Recurse -Force
}
Write-Host "Pacote criado em $zip"
