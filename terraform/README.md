# Mensageria na AWS

Para adaptar um serviço, use os [eventos e contratos](../docs/contratos.md). Este roteiro é para quem vai validar a infraestrutura. Execute os comandos na raiz do repositório em PowerShell 7.4 ou superior.

## Validar sem conta AWS

Instale o SDK .NET 10 e Terraform 1.11 ou superior da série 1.x no PATH. A primeira execução baixa as dependências.

```powershell
./scripts/validar.ps1
```

O script testa o cliente .NET e a função de prova, gera `.lab/queue-probe.zip` e valida o Terraform com provedor simulado. Os arquivos de versões acompanham o Git. Mantenha o diretório `.lab/`, planos, variáveis preenchidas e estados na sua máquina.

## Criar um laboratório individual

Use a AWS CLI v2 com o perfil temporário `fcg-lab`. No Learner Lab, confira saldo, serviços permitidos e tempo disponível. Configure as três credenciais de **AWS Details → AWS CLI** no perfil `[fcg-lab]` do arquivo pessoal `~/.aws/credentials`. Renove-as quando a sessão expirar. Não copie esse arquivo para o projeto.

```powershell
$env:AWS_PROFILE = 'fcg-lab'
$env:AWS_REGION = 'us-east-1'
$env:AWS_PAGER = ''
$tf = '-chdir=terraform/environments/dev'
$prefixo = 'fcg-lab-aluno'
if ($env:AWS_ACCESS_KEY_ID -or $env:AWS_SECRET_ACCESS_KEY -or $env:AWS_SESSION_TOKEN -or
    $env:FCG_EMULATOR -or $env:TF_WORKSPACE -or (Get-ChildItem Env:AWS_ENDPOINT_URL* -ErrorAction Ignore)) {
    throw 'Use uma sessão sem credenciais, workspace ou endpoints definidos por variáveis.'
}
aws sts get-caller-identity --query Account --output text
$vars = 'terraform/environments/dev/terraform.tfvars'
if (!(Test-Path $vars)) { Copy-Item "$vars.example" $vars }
```

Compare a conta com o console. Edite `terraform.tfvars` com os 12 dígitos em `account_id`, região autorizada, `environment = "lab"` e um `owner` exclusivo. Ajuste `$prefixo` para `fcg-lab-<owner>`. Comece com `enable_probe = false`. Se estiver retomando o laboratório, mantenha os valores e o estado originais.

No Academy, deixe `manage_iam = false` e omita `budget` se a instituição controlar o orçamento. A saída `policies` permite revisar as permissões. Em conta autorizada, `manage_iam` cria políticas e `runtime_roles` associa papéis existentes e distintos. O orçamento opcional cobre a conta inteira e envia alertas de gasto real e previsto. Alertas não interrompem recursos.

```powershell
terraform $tf init -input=false
terraform $tf workspace list
```

Somente na primeira criação, execute `terraform $tf workspace new $prefixo`. Para retomar, use `terraform $tf workspace select $prefixo`. Se houver recursos sem o estado correspondente, recupere o estado antes de prosseguir.

```powershell
terraform $tf workspace show
terraform $tf plan -input=false "-out=mensageria.tfplan"
```

Revise o plano. Espere três tópicos, quatro inscrições, quatro filas de consumo e quatro de erro, com as políticas correspondentes. Pare se houver recursos de outra equipe ou remoções inesperadas.

```powershell
terraform $tf apply "mensageria.tfplan"
./scripts/exportar-lab.ps1 -Prefixo $prefixo
./scripts/testar-fluxo.ps1 -Prefixo $prefixo -Etapa console
```

O cliente usa filas exclusivas do laboratório. Confira cadastro, pedido, aprovação, recusa, duplicatas e recuperação de falha. Não rode em paralelo com outros consumidores. Em falhas parciais, mantenha o estado e gere um novo plano.

## Provar o acionamento da Lambda (opcional)

Em `terraform.tfvars`, ative `enable_probe` e informe em `probe_role_arn` o ARN do papel de execução permitido pelo laboratório. A função valida eventos e registra IDs no CloudWatch, sem enviar e-mail.

```powershell
terraform $tf plan "-out=gatilho.tfplan"
```

Confira a função, o grupo de logs e o gatilho em `notifications-payment-processed`. Após revisar, aplique e atualize a configuração do cliente.

```powershell
terraform $tf apply "gatilho.tfplan"
./scripts/exportar-lab.ps1 -Prefixo $prefixo
aws lambda list-event-source-mappings --function-name "$prefixo-sqs-probe" --query 'EventSourceMappings[].[State,EventSourceArn]'
```

Aguarde `Enabled` antes de testar.

```powershell
./scripts/testar-fluxo.ps1 -Prefixo $prefixo -Etapa lambda
aws logs tail "/aws/lambda/$prefixo-sqs-probe" --since 15m --format short
./scripts/testar-fluxo.ps1 -Prefixo $prefixo -Etapa status
```

Espere dois sucessos e uma falha proposital. Repita apenas o status até a mensagem aparecer em `notifications-payment-processed-dlq`. Execute a recuperação uma vez e procure `Processado` para o mesmo `EventId`.

```powershell
./scripts/testar-fluxo.ps1 -Prefixo $prefixo -Etapa recuperar
aws logs tail "/aws/lambda/$prefixo-sqs-probe" --since 15m --format short
```

## Encerrar o laboratório

Use o mesmo perfil, diretório e workspace. Guarde as evidências antes de remover as filas e os logs. O encerramento da sessão do Academy não garante a remoção dos recursos.

```powershell
$tf = '-chdir=terraform/environments/dev'
$cfg = Get-Content .lab/messaging.json -Raw | ConvertFrom-Json
$atual = aws sts get-caller-identity --query Account --output text
if ($LASTEXITCODE -or $atual -ne $cfg.accountId -or $cfg.region -ne $env:AWS_REGION -or
    $cfg.environment -ne 'lab' -or $prefixo -notlike 'fcg-lab-*' -or
    $cfg.prefix -cne $prefixo -or (terraform $tf workspace show) -cne $prefixo) {
    throw 'Confira a conta, a região e o workspace do laboratório.'
}
terraform $tf state list
terraform $tf plan -destroy "-out=encerrar.tfplan"
```

Aplique somente se todos os recursos do plano pertencerem ao laboratório descartável. Confira o estado vazio e a ausência dos tópicos, filas, função, logs e recursos opcionais. Revise o saldo do Academy quando o painel atualizar.

```powershell
terraform $tf apply "encerrar.tfplan"
terraform $tf state list
aws sqs list-queues --queue-name-prefix "$prefixo-"
aws sns list-topics --query "Topics[?contains(TopicArn, '$prefixo-')]"
```

## Integração compartilhada

Um operador administra o estado. As APIs recebem apenas sua configuração e permissões. Use uma cópia limpa, um bucket S3 privado com versionamento e criptografia e os modelos [backend.tf.example](environments/dev/backend.tf.example) e [shared.s3.hcl.example](environments/dev/shared.s3.hcl.example). Copie-os sem a extensão `.example` e configure bucket e região. O operador precisa de acesso ao estado e ao arquivo de bloqueio do [backend S3](https://developer.hashicorp.com/terraform/language/backend/s3).

Use `environment = "shared"`, `owner = "equipe"`, `enable_probe = false` e `terraform $tf init "-backend-config=shared.s3.hcl"` com o mesmo diretório `dev`. Confira o workspace `fcg-shared-equipe` e o caminho `fcg/fcg-shared-equipe/messaging/terraform.tfstate`. Se o ambiente já existir, selecione o workspace existente. Revise o plano com o grupo. O cliente de prova e o encerramento acima são exclusivos do laboratório individual.
