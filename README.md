# FIAP Cloud Games | Infraestrutura da fase 3

Para rodar as quatro APIs na sua máquina, comece pelo **Docker Compose**. As imagens atuais usam PostgreSQL, RabbitMQ e Mailpit. A mensageria SNS/SQS é um ambiente separado enquanto os serviços migram. Subir o Compose ou o EKS não conecta as APIs à AWS automaticamente.

| Objetivo | Onde começar |
|---|---|
| Rodar a aplicação localmente | Passos abaixo, sem conta AWS |
| Adaptar uma API ao SNS/SQS | [Contratos e exemplos de eventos](docs/contratos.md) |
| Validar a mensageria ou criar um laboratório | [Terraform e Lambda de teste](terraform/README.md) |
| Integrar a UsersAPI ao API Gateway | [Rotas, autorização e teste do módulo Terraform](terraform/modules/gateway-users/README.md) |
| Implantar as imagens no Kubernetes da AWS | [EKS](docs/eks.md) |
| Validar entrada HTTPS e integração privada do API Gateway | [EP03-01](docs/gateway-ep03-01.md) |

Para verificar os arquivos AWS sem iniciar o Lab, use `./scripts/validar.ps1` para a mensageria e `./scripts/eks.ps1 validar` para o cluster. Os pré-requisitos de cada comando estão nos respectivos guias.

## Docker Compose

Use Docker Desktop com containers Linux e Compose v2. Abra o PowerShell na raiz do repositório.

```powershell
./scripts/preparar-local.ps1
docker compose -f docker-compose/docker-compose.yml config --quiet
docker compose -f docker-compose/docker-compose.yml up -d
docker compose -f docker-compose/docker-compose.yml ps -a
```

O primeiro comando cria `docker-compose/.env` e `k8s/config/.env` com senhas independentes. Pode rodar novamente sem sobrescrever arquivos. Preserve as senhas enquanto usar os volumes. O PostgreSQL cria os usuários e os bancos na primeira inicialização.

Aguarde as APIs iniciarem. O serviço `rabbitmq-bindings` configura as rotas e termina com código 0. Para investigar falhas, execute `docker compose -f docker-compose/docker-compose.yml logs --tail 50` localmente.

| Serviço | Endereço padrão |
|---|---|
| Users | [Saúde](http://localhost:5088/health) · [Chaves públicas](http://localhost:5088/.well-known/jwks.json) |
| Catalog | [Saúde](http://localhost:5081/health) |
| Payments | [Saúde](http://localhost:5082/health) |
| Notifications | [Saúde](http://localhost:5083/health) |
| RabbitMQ | [Painel](http://localhost:15672) com o usuário e a senha do ambiente |
| Mailpit | [Caixa de e-mail local](http://localhost:8025) |

Confira se as quatro rotas de saúde respondem com HTTP 200. Cadastre um usuário fictício pelo [Swagger do Users](http://localhost:5088/swagger) e confira o Mailpit. Se uma porta estiver ocupada, ajuste o valor no `docker-compose/.env` e recrie os serviços.

Para parar e manter os volumes, use `docker compose -f docker-compose/docker-compose.yml down`. A caixa do Mailpit é temporária.

## Kubernetes local (opcional)

Habilite o Kubernetes do Docker Desktop e instale o kubectl. Execute `./scripts/preparar-local.ps1` se ainda não o fez. Confira o contexto, o nó e a classe de armazenamento antes de aplicar os manifestos.

```powershell
kubectl --context docker-desktop get nodes
kubectl --context docker-desktop get storageclass
kubectl --context docker-desktop apply -k ./k8s
kubectl --context docker-desktop -n fcg-fase3 wait --for=condition=Available deployment --all --timeout=300s
kubectl --context docker-desktop -n fcg-fase3 wait --for=condition=complete job/rabbitmq-bindings --timeout=180s
kubectl --context docker-desktop -n fcg-fase3 get pods,pvc,svc
```

Espere sete Deployments disponíveis, dois volumes em `Bound` e o Job concluído. Para acessar um serviço, use um terminal por linha e uma porta livre. Encerre o encaminhamento com Ctrl+C.

```powershell
kubectl --context docker-desktop -n fcg-fase3 port-forward svc/usersapi 5088:8080
kubectl --context docker-desktop -n fcg-fase3 port-forward svc/catalogapi 5081:8080
kubectl --context docker-desktop -n fcg-fase3 port-forward svc/paymentsapi 5082:8080
kubectl --context docker-desktop -n fcg-fase3 port-forward svc/notifications-api 5083:80
kubectl --context docker-desktop -n fcg-fase3 port-forward svc/mailpit 8025:8025
kubectl --context docker-desktop -n fcg-fase3 port-forward svc/rabbitmq 15672:15672
```

Se o Catalog demorar a responder, confira o Users e a rota de chaves públicas. O Catalog usa JWKS no Kubernetes e lê a chave pública pelo volume `jwt-publica` no Compose. A chave privada fica no Users.

Para pausar, use `kubectl --context docker-desktop -n fcg-fase3 scale deployment --all --replicas=0`. Para retomar, use `--replicas=1`. Se o RabbitMQ for recriado, recrie o Job de rotas já concluído. Excluir o namespace pode apagar o banco e as chaves.

Use somente dados fictícios. Mantenha senhas, estados, planos e manifestos renderizados fora do Git.
