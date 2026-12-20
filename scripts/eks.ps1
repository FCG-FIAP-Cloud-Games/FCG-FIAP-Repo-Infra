#requires -Version 7.4
param(
    [ValidateSet('validar', 'implantar', 'testar')]
    [string]$Etapa = 'validar'
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$tf = '-chdir=terraform/environments/eks'

function Test-FcgManifests {
    $local = (kubectl kustomize k8s) -join "`n"
    $eks = (kubectl kustomize k8s-eks) -join "`n"
    if ([regex]::Matches($local, '(?m)^kind: PersistentVolumeClaim$').Count -ne 2 -or $local -match 'hostPath:') {
        throw 'A base local deve manter os dois volumes originais.'
    }
    if ($eks -match 'PersistentVolumeClaim|persistentVolumeClaim:|type: (LoadBalancer|NodePort)' -or
        $eks -notmatch 'path: /var/lib/fcg/users' -or $eks -notmatch 'path: /var/lib/fcg/postgres') {
        throw 'Confira os volumes e a exposição dos serviços do EKS.'
    }
    if ([regex]::Matches($eks, '(?m)^kind: Deployment$').Count -ne 7 -or
        [regex]::Matches($eks, '(?m)^kind: Secret$').Count -ne 1) {
        throw 'Esperados sete Deployments e um Secret no laboratório.'
    }
    $secretName = [regex]::Match($local, 'name: fcg-secrets-[a-z0-9]+').Value
    if (!$secretName -or $eks.Contains($secretName)) { throw 'Use senhas diferentes no EKS.' }
    Write-Host 'Manifestos local e EKS validados. Serviços internos e credenciais separadas.'
}

function Test-FcgApis {
    kubectl @kube wait --for=condition=Available deployment --all --timeout=420s
    kubectl @kube wait --for=condition=complete job/rabbitmq-bindings --timeout=180s
    foreach ($service in 'usersapi', 'catalogapi', 'paymentsapi', 'notifications-api') {
        kubectl @kube get --raw "$proxy/${service}:http/proxy/health" | Out-Null
        Write-Host "$service respondeu em /health"
    }
}

function Get-FcgPersistence {
    $db = kubectl @kube exec deployment/postgres -- psql -U postgres -Atc 'select system_identifier from pg_control_system()'
    $jwks = kubectl @kube get --raw "$proxy/usersapi:http/proxy/.well-known/jwks.json" | ConvertFrom-Json
    if (!$db -or !$jwks.keys[0].n) { throw 'Não foi possível verificar a identidade do banco e a chave pública.' }
    "$db/$($jwks.keys[0].n)"
}

Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    if ($Etapa -eq 'validar') {
        ./scripts/preparar-local.ps1 -Eks
        Test-FcgManifests
        terraform $tf fmt -check -recursive
        terraform $tf init -input=false
        terraform $tf validate
        terraform $tf test
        return
    }

    # Não herdar o cluster ativo do Docker Desktop nem modificar o kubeconfig padrão.
    $cluster = terraform $tf output -raw cluster_arn
    $account = aws sts get-caller-identity --query Account --output text
    if ($account -notmatch '^[0-9]{12}$' -or $cluster -ne "arn:aws:eks:us-east-1:${account}:cluster/fcg-eks-lab") {
        throw 'Conta ou cluster diferente do estado do Terraform. Confira o perfil AWS.'
    }
    $config = Join-Path (Get-Location) '.lab/eks.kubeconfig'
    [void][IO.Directory]::CreateDirectory((Split-Path $config))
    aws eks update-kubeconfig --name fcg-eks-lab --region us-east-1 --kubeconfig $config --alias fcg-eks-lab | Out-Null
    $kube = @('--kubeconfig', $config, '--context', 'fcg-eks-lab', '-n', 'fcg-fase3')
    $proxy = '/api/v1/namespaces/fcg-fase3/services'

    if ($Etapa -eq 'implantar') {
        Test-FcgManifests
        kubectl @kube wait node --all --for=condition=Ready --timeout=300s
        kubectl @kube apply --server-side -k k8s-eks
        Test-FcgApis
        return
    }

    # Reinicia somente os dois pods com dados, no cluster temporário.
    Test-FcgApis
    $before = Get-FcgPersistence
    foreach ($app in 'postgres', 'usersapi') {
        kubectl @kube rollout restart "deployment/$app"
        kubectl @kube rollout status "deployment/$app" --timeout=300s
    }
    Test-FcgApis
    if ($before -cne (Get-FcgPersistence)) { throw 'O banco ou a chave de Users mudou após reiniciar.' }
    Write-Host 'Mesmo banco e mesma chave pública após o reinício dos pods.'
} finally {
    Pop-Location
}
