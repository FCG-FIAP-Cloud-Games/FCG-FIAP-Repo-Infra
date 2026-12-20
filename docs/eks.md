# Kubernetes no Amazon EKS

O [card #84](https://github.com/gapima/FCG/issues/84) usa as imagens da [base local](../k8s/kustomization.yaml) com [ajustes para EKS](../k8s-eks/kustomization.yaml). O primeiro teste mantém RabbitMQ e NotificationsAPI. A [integração com SNS/SQS](contratos.md) requer imagens adaptadas e permissões por serviço.

## Validar sem criar recursos

Use PowerShell 7.4 ou superior, Terraform 1.11 ou superior da série 1.x e kubectl com Kustomize. Execute o comando abaixo na raiz do repositório.

```powershell
./scripts/eks.ps1 validar
```

O script prepara as senhas locais e do EKS separadamente, confere os manifestos e executa testes com provedor simulado. Preserve `k8s-eks/.env` enquanto o banco existir.

## Planejar a implantação

Reserve saldo e tempo para criar e remover o ambiente. O [Terraform do EKS](../terraform/environments/eks/main.tf) cria um cluster em `us-east-1`, um modelo de execução e um grupo com um nó `t3.large`. Usa sub-redes públicas padrão em pelo menos duas zonas e restringe o acesso público de administração ao IPv4 do operador. Os serviços são internos.

O banco e as chaves do Users ficam no disco criptografado de 20 GiB do nó. **Substituir ou remover esse nó apaga os dados.** Use apenas dados fictícios.

Configure a AWS CLI v2 com o [perfil do laboratório](../terraform/README.md). Confira a conta, o IP público e os papéis autorizados pelo curso.

```powershell
$env:AWS_PROFILE = 'fcg-lab'
$env:AWS_REGION = 'us-east-1'
$env:AWS_PAGER = ''
$tf = '-chdir=terraform/environments/eks'
aws sts get-caller-identity --query Account --output text
aws eks list-clusters
aws iam list-roles --query "Roles[?contains(RoleName, 'Eks') || contains(RoleName, 'EKS')].RoleName"
(Invoke-RestMethod https://checkip.amazonaws.com).Trim()
$vars = 'terraform/environments/eks/terraform.tfvars'
if (!(Test-Path $vars)) { Copy-Item "$vars.example" $vars }
```

Edite o arquivo com a conta, o IPv4 sem máscara e os nomes dos papéis do cluster e do nó. Use o workspace `default` deste diretório. Se já existir um cluster `fcg-eks-lab` sem o estado correspondente, pare e consulte o operador.

```powershell
terraform $tf workspace show
terraform $tf plan "-out=eks.tfplan"
```

## Implantar e testar

Confira se o plano preserva a rede, os papéis do Academy e a mensageria. Depois da revisão, aplique o plano e valide as APIs.

```powershell
terraform $tf apply "eks.tfplan"
./scripts/eks.ps1 implantar
./scripts/eks.ps1 testar
```

A implantação usa `.lab/eks.kubeconfig` e verifica os sete Deployments, o Job de rotas e a saúde das quatro APIs. O teste reinicia PostgreSQL e Users, depois compara o identificador do banco e a chave pública. Execute antes de abrir o ambiente ao grupo.

Para investigar falhas ou acessar [Users](http://localhost:5088/health), use o contexto dedicado. Encerre o encaminhamento com Ctrl+C.

```powershell
$k = @('--kubeconfig', '.lab/eks.kubeconfig', '--context', 'fcg-eks-lab', '-n', 'fcg-fase3')
kubectl @k get pods,svc,job
kubectl @k get events --sort-by=.lastTimestamp
kubectl @k port-forward svc/usersapi 5088:8080
```

## Remover o cluster

Mesmo em caso de falha parcial, preserve o estado. Revise `terraform $tf plan -destroy "-out=remover.tfplan"` no mesmo diretório e confirme que o plano inclui somente o laboratório EKS. Se o plano estiver correto, aplique a remoção e confira o resultado.

```powershell
terraform $tf apply "remover.tfplan"
terraform $tf state list
aws eks list-clusters --region us-east-1
```

Confira o estado vazio, o término do nó e a remoção de discos e interfaces do laboratório no EC2. A mensageria tem estado independente. Encerrar a sessão do Academy não comprova a remoção. Verifique o saldo após a atualização do painel.
