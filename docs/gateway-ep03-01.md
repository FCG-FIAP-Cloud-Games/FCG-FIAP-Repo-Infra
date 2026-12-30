# EP03-01 — API Gateway e integração privada com EKS

## Arquitetura implementada

- O gateway usa API Gateway HTTP API v2. O endpoint de entrada é HTTPS no domínio gerenciado pela AWS e o estágio `$default` publica rotas automaticamente.
- Um VPC Link v2 privado conecta o HTTP API a um listener TCP de porta 80 num NLB `internal` criado por Terraform.
- O NLB encaminha para NodePort `32080` do backend ASP.NET Core no EKS. O Service é `NodePort`, não cria balanceador próprio e não está incluído na Kustomização local.
- O Terraform consulta a VPC, subnets e security group do EKS e o Auto Scaling Group do managed node group. O ASG mantém os nós registrados no target group durante substituições e escala.
- Os SGs permitem VPC Link → NLB → SG de nós na porta do backend. O NLB usa IP interno e não tem listener público. O módulo HTTP API expõe `route_keys`, `authorizer_id` e `authorization_type` para os próximos cards.
- O estado do Gateway fica separado em `terraform/environments/gateway`; o ambiente não cria nem remove o cluster EKS.

Esta configuração segue a infraestrutura do EP01 em `origin/develop`: cluster `fcg-eks-lab`, managed node group `apis`, região `us-east-1` e subnets da VPC do cluster. O cluster da branch usa subnets padrão AWS e um nó `t3.large`; confirme os IDs/AZs e o estado real antes do plano.

## Conta, permissões e custo

Use credenciais temporárias e confira conta e região antes de planejar. O provider protege a conta com `allowed_account_ids`. O operador precisa de leitura de EKS/EC2/Auto Scaling e permissões para API Gateway v2, EC2 security groups/regras, ELBv2, Auto Scaling target group attachments e CloudWatch Logs. Para a prova, também precisa publicar a imagem no ECR e aplicar Deployment/Service no EKS.

Confira quotas regionais de HTTP API, VPC Link/ENIs, security groups e NLB, além do saldo/orçamento do laboratório. API Gateway, NLB, tráfego e os recursos do EKS têm custos separados; o NLB usa cross-zone para alcançar o único nó do laboratório nas duas zonas do balanceador. Remova o Gateway após a validação.

## Publicar e aplicar o backend de prova

O Dockerfile está em `tools/FCG.GatewayProbe`. Defina a região e a conta AWS, crie um repositório ECR autorizado para a equipe e publique uma tag fixa:

```bash
export AWS_PROFILE=fcg-lab
export AWS_REGION=us-east-1
export AWS_PAGER=""
export AWS_ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
export IMAGE_URI="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/fcg-gateway-probe:ep03-01"

aws ecr create-repository --repository-name fcg-gateway-probe --image-scanning-configuration scanOnPush=true
aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
docker build -t "$IMAGE_URI" tools/FCG.GatewayProbe
docker push "$IMAGE_URI"
```

Substitua o placeholder de imagem em `k8s-eks/gateway-probe/deployment.yaml` pela URI publicada e aplique apenas a Kustomização da prova:

```bash
kubectl --kubeconfig .lab/eks.kubeconfig --context fcg-eks-lab apply -k k8s-eks/gateway-probe
kubectl --kubeconfig .lab/eks.kubeconfig --context fcg-eks-lab -n fcg-fase3 rollout status deployment/gateway-probe
kubectl --kubeconfig .lab/eks.kubeconfig --context fcg-eks-lab -n fcg-fase3 get service gateway-probe
```

O Service abre NodePort 32080 nos nós, mas não cria endpoint público. O Terraform cria o NLB interno, registra o ASG do managed node group e permite a porta no SG dos nós somente do SG do NLB. Antes do `apply`, confirme que o SG do cluster não contém outra regra pública mais ampla para 32080; Terraform não remove regras preexistentes que não administra.

## Terraform

Copie `terraform/environments/gateway/terraform.tfvars.example` para `terraform/environments/gateway/terraform.tfvars`. Informe o ID da conta autorizada, região, cluster/node group existentes e origens CORS permitidas. A VPC, as subnets e o SG vêm dos dados do EKS. O arquivo local está no `.gitignore`.

Use Terraform 1.11 ou superior da série 1.x e o provider AWS 6.75.x fixado no lockfile:

```bash
terraform -chdir=terraform/environments/gateway init
terraform fmt -check -recursive
terraform -chdir=terraform/environments/gateway validate
terraform -chdir=terraform/environments/gateway test
terraform -chdir=terraform/environments/gateway plan -out=gateway.tfplan
```

Revise que o plano fica na conta e VPC do EKS e contém HTTP API, VPC Link, rotas, estágio, grupo de logs, SGs dedicados, NLB interno, listener, target group e attachment ao ASG `apis`. A porta 32080 deve aceitar somente o SG do NLB; o NLB deve aceitar somente o SG do VPC Link. Pare se o plano incluir alterações no EKS, no node group, nas APIs finais ou em regras mais amplas.

Depois da revisão, aplique e capture a URL:

```bash
terraform -chdir=terraform/environments/gateway apply gateway.tfplan
terraform -chdir=terraform/environments/gateway output -raw gateway_url
```

As rotas de prova são `ANY /health` e `ANY /`. CORS permite por padrão `http://localhost:3000`, configurável por `allowed_origins`. O estágio limita rajada a 50 e média a 25 requisições/s. Os logs são retidos por sete dias e registram request ID, rota, status, tamanho da resposta e horário, sem corpo, headers ou IP de origem.

## Aceite independente

Consulte o target group e confirme que o nó do EKS está `healthy`, então chame o endpoint HTTPS público do Gateway:

```bash
curl --fail --show-error "$(terraform -chdir=terraform/environments/gateway output -raw gateway_url)/health"
```

O resultado esperado é HTTP 200 com JSON contendo `service: fcg-gateway-probe` e `status: ok`. A requisição valida HTTPS de entrada, rota, VPC Link, NLB interno, regra de SG e resposta do backend. Não usa UsersAPI, CatalogAPI, PaymentsAPI ou authorizer definitivo.

Para diagnóstico interno, sem expor o Service:

```bash
kubectl --kubeconfig .lab/eks.kubeconfig --context fcg-eks-lab -n fcg-fase3 port-forward service/gateway-probe 18080:80
curl --fail http://localhost:18080/health
```

## Rotas e Authorizer dos próximos cards

O ambiente aceita `route_keys`, `authorizer_id` e `authorization_type` (`NONE`, `JWT` ou `CUSTOM`). Na prova, a autorização fica em `NONE`. Os próximos cards podem acrescentar rotas e fornecer o ID/tipo do authorizer correspondente sem alterar a integração privada.

## Remoção e rollback

Em falha, preserve o estado e colete `kubectl describe`, estado do target group e logs do HTTP API. Ajuste a configuração e gere novo plano. Não remova o EKS nem a VPC.

Para remover somente os recursos do Gateway, no mesmo diretório e com as mesmas credenciais:

```bash
terraform -chdir=terraform/environments/gateway plan -destroy -out=gateway-destroy.tfplan
```

Confirme que o plano lista apenas API Gateway, VPC Link, logs, SGs, NLB, target group, listener e attachment. Aplique e depois remova a prova Kubernetes:

```bash
terraform -chdir=terraform/environments/gateway apply gateway-destroy.tfplan
kubectl --kubeconfig .lab/eks.kubeconfig --context fcg-eks-lab delete -k k8s-eks/gateway-probe
```

Não apague recursos manualmente antes do `destroy`. Confirme que o attachment saiu do ASG, o NLB e VPC Link foram excluídos e não há regras NodePort de propriedade deste ambiente.

## Limites operacionais

- O Gateway depende do cluster EKS e do managed node group do EP01 já existentes e saudáveis. O ambiente consulta esses recursos; não os cria.
- Nenhuma chamada à conta foi possível durante a implementação, portanto permissões, quotas, saldo, SG atual, estado do cluster e resposta AWS precisam ser verificados na sessão autorizada antes de `apply`.
- VPC Link v2 fica inativo após 60 dias sem tráfego e pode levar alguns minutos para reativar; a primeira chamada depois desse período pode falhar enquanto as ENIs são recriadas.

## Referências AWS

- [API Gateway VPC Link v2](https://docs.aws.amazon.com/apigateway/latest/developerguide/apigateway-vpc-links-v2.html)
- [Security groups para Network Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/network/load-balancer-security-groups.html)
- [Target groups do Network Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/network/load-balancer-target-groups.html)
