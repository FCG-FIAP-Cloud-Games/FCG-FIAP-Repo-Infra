# FIAP Cloud Games · Infraestrutura da fase 3

Este repositório reúne o ambiente local que o grupo usa para testar as quatro APIs e a preparação para a AWS. O [card #81](https://github.com/gapima/FCG/issues/81) organiza essa base. A configuração do Terraform começa no [#76](https://github.com/gapima/FCG/issues/76).

**Para começar**, escolha Compose ou Kubernetes local. Ambos usam imagens publicadas, PostgreSQL, RabbitMQ e uma caixa de entrada local. Você só precisa clonar este repositório. Nenhuma etapa deste guia exige uma conta AWS.

```mermaid
flowchart LR
    U[Users] -->|cadastro| R[RabbitMQ]
    C[Catalog] -->|pedido| R
    R --> P[Payments]
    P -->|resultado| R
    R --> C
    R --> N[Notifications]
    N -->|SMTP local| M[Mailpit]
    C -. chaves públicas no Kubernetes .-> U
```

Cada API tem seu próprio banco no mesmo servidor PostgreSQL. As mensagens do laboratório ficam no [Mailpit](https://mailpit.axllent.org/docs/install/docker/). Use dados fictícios, pois a caixa de entrada é compartilhada no ambiente local.

## 1. Preparar a máquina

Use PowerShell na raiz do repositório e Docker Desktop com containers Linux. Para Kubernetes, habilite o cluster local e instale o kubectl. Execute uma vez por clone.

```powershell
./scripts/preparar-local.ps1
```

O [script](scripts/preparar-local.ps1) gera senhas diferentes nos arquivos locais `docker-compose/.env` e `k8s/config/.env` a partir dos modelos de cada pasta. Rodar novamente preserva os valores. Guarde esses arquivos enquanto usar os volumes. O PostgreSQL só cria os usuários na primeira inicialização de um volume vazio.

O projeto Compose e o namespace Kubernetes usam o nome **fcg-fase3**. Seus dados são independentes. O ambiente anterior, `fcg-demo`, fica separado. Se ele estiver rodando, escolha portas livres em `docker-compose/.env` ou mude a porta à esquerda do `:` no port-forward. Nenhum volume anterior precisa ser apagado.

## 2A. Docker Compose

```powershell
docker compose -f docker-compose/docker-compose.yml config --quiet
docker compose -f docker-compose/docker-compose.yml up -d
docker compose -f docker-compose/docker-compose.yml ps -a
```

Aguarde o PostgreSQL, RabbitMQ e Users ficarem saudáveis. O serviço `rabbitmq-bindings` prepara as rotas uma vez e deve terminar com código **0**. Os demais continuam em execução. Teste os endereços da seção 3.

Para parar preservando os volumes, execute `docker compose -f docker-compose/docker-compose.yml down`. A caixa do Mailpit é temporária.

## 2B. Kubernetes local

Confira se o nó está Ready e existe uma classe de armazenamento padrão para os dois volumes. O primeiro comando de montagem descarta a saída porque ela contém um Secret. Aplique o conjunto completo pelo Kustomize para incluir o namespace, os scripts e as senhas.

```powershell
kubectl --context docker-desktop get nodes
kubectl --context docker-desktop get storageclass
kubectl kustomize ./k8s | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Revise a preparação local e os manifestos" }
kubectl --context docker-desktop apply -k ./k8s
kubectl --context docker-desktop -n fcg-fase3 wait --for=condition=Available deployment --all --timeout=300s
kubectl --context docker-desktop -n fcg-fase3 wait --for=condition=complete job/rabbitmq-bindings --timeout=180s
kubectl --context docker-desktop -n fcg-fase3 get pods,pvc,svc
```

Na primeira inicialização, as APIs podem reiniciar enquanto o banco prepara os dados. Espere sete Deployments disponíveis, dois volumes em Bound e o Job de bindings em Complete. Se o tempo esgotar, confira os eventos com `kubectl --context docker-desktop -n fcg-fase3 get events --sort-by=.lastTimestamp`.

Para acessar um serviço, execute a linha correspondente em um terminal separado. Encerre com Ctrl+C.

```powershell
kubectl --context docker-desktop -n fcg-fase3 port-forward svc/usersapi 5088:8080
kubectl --context docker-desktop -n fcg-fase3 port-forward svc/catalogapi 5081:8080
kubectl --context docker-desktop -n fcg-fase3 port-forward svc/paymentsapi 5082:8080
kubectl --context docker-desktop -n fcg-fase3 port-forward svc/notifications-api 5083:80
kubectl --context docker-desktop -n fcg-fase3 port-forward svc/mailpit 8025:8025
kubectl --context docker-desktop -n fcg-fase3 port-forward svc/rabbitmq 15672:15672
```

Para pausar o laboratório, use `kubectl --context docker-desktop -n fcg-fase3 scale deployment --all --replicas=0`. Para voltar, use `--replicas=1` e confira os serviços novamente. PostgreSQL e as chaves do Users usam volumes persistentes. O RabbitMQ no Kubernetes é temporário. Após recriar o broker, recrie também o Job de bindings concluído para restabelecer as rotas. Excluir o namespace pode apagar os dados persistentes.

## 3. Conferir o resultado

| Serviço | Endereço padrão | Verificação |
|---|---|---|
| [Users](https://github.com/FCG-FIAP-Cloud-Games/FCG.UsersAPI) | [Saúde](http://localhost:5088/health) | [Chaves públicas](http://localhost:5088/.well-known/jwks.json) com ao menos uma chave |
| [Catalog](https://github.com/FCG-FIAP-Cloud-Games/FCG.CatalogAPI) | [Saúde](http://localhost:5081/health) | Resposta HTTP 200 |
| [Payments](https://github.com/FCG-FIAP-Cloud-Games/FCG.PaymentsAPI) | [Saúde](http://localhost:5082/health) | Resposta HTTP 200 |
| [Notifications](https://github.com/FCG-FIAP-Cloud-Games/FCG.NotificationsAPI) | [Saúde](http://localhost:5083/health) | Resposta HTTP 200 |
| RabbitMQ | [Gerenciamento](http://localhost:15672) | Use RABBITMQ_USER e RABBITMQ_PASSWORD do ambiente escolhido |
| Mailpit | [Caixa local](http://localhost:8025) | Confira a mensagem após cadastrar um usuário fictício |

Um retorno 200 mostra que a API responde. Para testar a integração, cadastre um usuário fictício no Swagger do Users e procure a nova mensagem no Mailpit. O SMTP é interno. Não são necessárias credenciais de e-mail.

## 4. Onde alterar

| Caminho | Responsabilidade |
|---|---|
| [docker-compose](docker-compose/docker-compose.yml) | Serviços, imagens, portas e volumes do Compose |
| [k8s](k8s/kustomization.yaml) | Entrada única do Kubernetes local, configurações e serviços |
| [Inicialização do PostgreSQL](k8s/init-db/01-create-databases.sh) e [rotas RabbitMQ](k8s/rabbitmq/create-bindings.sh) | Scripts compartilhados pelos dois ambientes. O Compose monta os arquivos e o Kustomize gera os ConfigMaps |
| [Users](k8s/users-api/README.md) e [Catalog](k8s/catalog-api/README.md) | Persistência e distribuição das chaves públicas |
| [terraform](terraform/README.md) | Organização proposta para a infraestrutura compartilhada da AWS |

## 5. O que continua durante a migração

| Componente | Quando rever |
|---|---|
| RabbitMQ e bindings | Após validar publicação, consumo, repetição e recuperação de falhas na nova mensageria. O uso de SNS ainda depende do grupo |
| NotificationsAPI e Mailpit | Após validar o acionamento da Lambda por mensagem e o resultado do envio. O código e a infraestrutura da função ficam no repositório dela |
| PostgreSQL e volumes | Quando houver decisão de hospedagem e um teste de persistência e recuperação dos dados |
| Compose e Kubernetes local | Manter enquanto tiverem uso nos testes. Se o grupo escolher EKS, adaptar armazenamento, acesso, rede e segredos antes da implantação |

**Limite de uso** — Os manifestos atuais ativam recursos de demonstração. Use apenas em laboratório local. Não publique arquivos `.env`, saídas completas de `docker compose config`, manifestos renderizados ou estados do Terraform.
