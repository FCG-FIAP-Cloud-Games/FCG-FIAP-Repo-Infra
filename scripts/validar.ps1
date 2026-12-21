#requires -Version 7.4
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$workspace = $env:TF_WORKSPACE
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    $tf = '-chdir=terraform/environments/dev'
    dotnet restore FCG.Infra.slnx --locked-mode
    dotnet test FCG.Infra.slnx -c Release --no-restore
    ./scripts/empacotar-prova.ps1
    terraform fmt -check -recursive terraform
    $env:TF_WORKSPACE = 'fcg-lab-local'
    terraform $tf init -backend=false -input=false
    terraform $tf validate
    terraform $tf test
} finally {
    $env:TF_WORKSPACE = $workspace
    Pop-Location
}
