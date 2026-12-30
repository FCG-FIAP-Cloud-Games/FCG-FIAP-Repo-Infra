#Requires -Version 7.2
param([string]$Mirror)
$ErrorActionPreference = 'Stop'
$env:AWS_EC2_METADATA_DISABLED = 'true'
$env:CHECKPOINT_DISABLE = '1'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$work = Join-Path $root ('.lab/jwt06-' + [guid]::NewGuid().ToString('N'))
$gateway = "$work/modules/private-http-api"
$lab = "$work/environments/gateway"
$init = @('init','-backend=false','-input=false','-lockfile=readonly')
if ($Mirror) { $init += "-plugin-dir=$((Resolve-Path $Mirror).Path)" }

function Invoke-CheckedTerraform {
    & terraform @args
    if ($LASTEXITCODE) { throw "Falha em terraform $args" }
}

# Só aceita o formato conhecido do módulo. As substituições ocorrem na cópia.
function Update-ProposalLine([string]$File, [string]$Before, [string]$After) {
    $path = Join-Path $gateway $File
    $content = [IO.File]::ReadAllText($path)
    if ([regex]::Matches($content, [regex]::Escape($Before)).Count -ne 1) {
        throw "Revisar a proposta após alteração da EP03-01 em $File"
    }
    [IO.File]::WriteAllText($path, $content.Replace($Before, $After))
}

Invoke-CheckedTerraform "-chdir=$PSScriptRoot" fmt -check -recursive
try {
    New-Item -ItemType Directory -Path "$gateway/tests","$work/modules/jwt-authorizer","$lab/tests" | Out-Null
    Copy-Item "$root/terraform/modules/private-http-api/*.tf" $gateway
    Copy-Item "$root/terraform/modules/jwt-authorizer/*.tf" "$work/modules/jwt-authorizer"
    Copy-Item "$root/terraform/environments/gateway/*.tf" $lab
    Copy-Item "$root/terraform/environments/gateway/tests/gateway.tftest.hcl" "$lab/tests"
    foreach ($dir in $gateway,$lab) {
        Copy-Item "$root/terraform/environments/gateway/.terraform.lock.hcl" $dir
    }
    Copy-Item "$root/.lab/jwt-authorizer.zip" $gateway
    Copy-Item "$PSScriptRoot/route_contract.tf" $gateway
    Copy-Item "$PSScriptRoot/routes.tftest.hcl" "$gateway/tests"
    Copy-Item "$PSScriptRoot/integration" "$gateway/tests" -Recurse

    Update-ProposalLine main.tf 'for_each = var.route_keys' 'for_each = local.routes'
    Update-ProposalLine main.tf 'route_key          = each.value' 'route_key          = each.key'
    Update-ProposalLine main.tf 'var.authorizer_id == null ? "NONE" : var.authorization_type' 'each.value.authorization_type'
    Update-ProposalLine main.tf 'authorizer_id      = var.authorizer_id' 'authorizer_id      = each.value.authorizer_id'
    Update-ProposalLine variables.tf 'default     = ["ANY /health", "ANY /"]' 'default     = []'

    foreach ($dir in $gateway,$lab) {
        Invoke-CheckedTerraform "-chdir=$dir" fmt -check -recursive
        Invoke-CheckedTerraform "-chdir=$dir" @init -no-color
        Invoke-CheckedTerraform "-chdir=$dir" validate -no-color
        if ($dir -eq $lab) {
            Invoke-CheckedTerraform "-chdir=$dir" test -no-color
            continue
        }

        # Conferir o plano completo, inclusive recursos fora dos outputs do módulo.
        $events = & terraform "-chdir=$dir" test -json -verbose | ForEach-Object {
            ConvertFrom-Json -InputObject $_ -AsHashtable -Depth 100
        }
        $code = $LASTEXITCODE
        $events | Where-Object { $_.type -eq 'test_summary' -or ($code -and $_.type -eq 'diagnostic') } | ForEach-Object { $_.'@message' }
        if ($code) { throw "Falha nos planos simulados da JWT-06" }
        $plan = @($events | Where-Object { $_.type -eq 'test_plan' -and $_.'@testrun' -eq 'integration' })
        if ($plan.Count -ne 1) { throw 'Plano integrado ausente ou ambíguo.' }
        $resources = $plan[0].test_plan.resource_changes
        $routes = @($resources | Where-Object type -eq 'aws_apigatewayv2_route')
        if (@($resources | Where-Object type -eq 'aws_apigatewayv2_api').Count -ne 1 -or
            @($resources | Where-Object type -eq 'aws_apigatewayv2_authorizer').Count -ne 1 -or
            $routes.Count -ne 16 -or
            @($routes | ForEach-Object { $_.change.after.route_key } | Sort-Object -Unique).Count -ne 16) {
            throw 'Esperados uma API, um Authorizer e 16 rotas distintas.'
        }
        foreach ($route in $routes) {
            $key = $route.change.after.route_key
            if ($route.address -cne ('module.gateway.aws_apigatewayv2_route.this["' + $key + '"]') -or
                $route.change.after.api_id -ne 'api123') { throw "Endereço ou API divergente para $key" }
        }
        Write-Output 'Plano integrado confirmado com uma API, um Authorizer e 16 endereços únicos.'
    }
} finally {
    if ((Split-Path $work -Parent) -eq (Join-Path $root '.lab') -and (Split-Path $work -Leaf) -match '^jwt06-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $work -Recurse -Force
    }
}
