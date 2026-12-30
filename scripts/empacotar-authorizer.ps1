#Requires -Version 7.2
[CmdletBinding()]
param([string]$PackageSource)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$name = 'FCG.Gateway.Authorizer'
$project = Join-Path $root "src/$name/$name.csproj"
$lab = Join-Path $root '.lab'
$build = Join-Path $lab ('jwt-build-' + [guid]::NewGuid().ToString('N'))
$zip = Join-Path $lab 'jwt-authorizer.zip'
$handler = ($name + '::' + $name + '.Function::FunctionHandler')
if ((dotnet --version) -notmatch '^10\.') { throw 'Use o SDK .NET 10.' }
$restoreArgs = @('--locked-mode')
if ($PackageSource) { $restoreArgs += @('--source', $PackageSource) }
dotnet restore $project @restoreArgs
if ($LASTEXITCODE) { throw 'Falha no restore.' }

New-Item -ItemType Directory -Path $build | Out-Null
try {
    $publish = Join-Path $build 'publish'
    dotnet publish $project -c Release -f net10.0 --no-restore --self-contained false -o $publish -p:UseAppHost=false -p:DebugType=None -p:ContinuousIntegrationBuild=true
    if ($LASTEXITCODE) { throw 'Falha no publish.' }
    $runtime = Get-Content (Join-Path $publish "$name.runtimeconfig.json") -Raw | ConvertFrom-Json
    if ($runtime.runtimeOptions.tfm -ne 'net10.0' -or $runtime.runtimeOptions.framework.name -ne 'Microsoft.NETCore.App') {
        throw 'Runtime incompatível.'
    }

    # Verifica o tipo e o método no PE sem instanciar a Lambda nem ler credenciais.
    $pe = [System.Reflection.PortableExecutable.PEReader]::new([IO.File]::OpenRead((Join-Path $publish "$name.dll")))
    try {
        $md = [System.Reflection.Metadata.PEReaderExtensions]::GetMetadataReader($pe)
        $found = $false
        foreach ($handle in $md.TypeDefinitions) {
            $type = $md.GetTypeDefinition($handle)
            if ($md.GetString($type.Namespace) -ne $name -or $md.GetString($type.Name) -ne 'Function') { continue }
            foreach ($methodHandle in $type.GetMethods()) {
                $method = $md.GetMethodDefinition($methodHandle)
                if ($md.GetString($method.Name) -ceq 'FunctionHandler' -and
                    ($method.Attributes -band [Reflection.MethodAttributes]::MemberAccessMask) -eq [Reflection.MethodAttributes]::Public) {
                    $found = $true
                }
            }
        }
        if (!$found -or $md.GetString($md.GetAssemblyDefinition().Name) -cne $name) { throw "Handler ausente: $handler" }
    } finally { $pe.Dispose() }

    $required = @("$name.dll", "$name.runtimeconfig.json", "$name.deps.json", 'Amazon.Lambda.Core.dll',
        'Amazon.Lambda.Serialization.SystemTextJson.dll', 'AWSSDK.Core.dll',
        'Microsoft.IdentityModel.JsonWebTokens.dll', 'Microsoft.IdentityModel.Tokens.dll')
    $deps = Get-Content (Join-Path $publish "$name.deps.json") -Raw | ConvertFrom-Json -AsHashtable
    foreach ($lib in $deps.targets[$deps.runtimeTarget.name].Values) {
        if ($lib.runtime) { foreach ($dll in $lib.runtime.Keys) { $required += [IO.Path]::GetFileName($dll) } }
    }
    $tempZip = Join-Path $build 'package.zip'
    $archive = [IO.Compression.ZipFile]::Open($tempZip, 'Create')
    try {
        [string[]]$files = Get-ChildItem $publish -File | Where-Object { $_.Name -like '*.dll' -or $_.Name -in @("$name.runtimeconfig.json", "$name.deps.json") } | Select-Object -ExpandProperty Name
        [Array]::Sort($files, [StringComparer]::Ordinal)
        foreach ($file in $files) {
            $entry = $archive.CreateEntry($file)
            $entry.LastWriteTime = [DateTimeOffset]::new(2000,1,1,0,0,0,[TimeSpan]::Zero)
            $target = $entry.Open()
            try { $target.Write([IO.File]::ReadAllBytes((Join-Path $publish $file))) }
            finally { $target.Dispose() }
        }
    } finally { $archive.Dispose() }

    $check = [IO.Compression.ZipFile]::OpenRead($tempZip)
    try {
        foreach ($file in $required) {
            if ($check.GetEntry($file).Length -le 0) { throw "Dependência ausente: $file" }
        }
    } finally { $check.Dispose() }
    Copy-Item -LiteralPath $tempZip -Destination $zip -Force
    $sha = [Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($zip)))
    Write-Output "Handler $handler"
    Write-Output "ZIP $zip ($((Get-Item $zip).Length) bytes)"
    Write-Output "source_code_hash $sha"
} finally {
    $resolved = (Resolve-Path -LiteralPath $build).Path
    if ((Split-Path -Parent $resolved) -eq $lab -and (Split-Path -Leaf $resolved) -match '^jwt-build-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
