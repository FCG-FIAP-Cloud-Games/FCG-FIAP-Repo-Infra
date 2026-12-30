# JWT-06 — Proteção por rota | EP03-04 · #93

**Proposta isolada para aprovação coletiva.** Nenhuma rota mudou no ambiente compartilhado. O código executável está em `terraform/proposals/jwt-06`. A simulação usa uma cópia temporária da EP03-01 e o módulo da JWT-05.

## Diagnóstico de 29/12/2026

Os SHAs locais coincidiram com o GitHub. Infra `feature/ep03-04-jwt-security` em `1fdfc0d`, `develop` em `594b13b` e `feature/ep03-01-api-gateway` em `83ba5ec`. Não houve divergência nos arquivos do Gateway entre essas referências. Não foram localizadas branches da EP03-02/03 nem PRs correspondentes na consulta EP03 da Infra. Isso deixa a compatibilidade dessas frentes em aberto.

O root `terraform/environments/gateway` controla a prova com NLB interno, NodePort 32080 e health check privado. O módulo `terraform/modules/private-http-api` usa um único HTTP_PROXY via VPC Link. O método ANY da integração não publica uma rota ANY por si só. O recurso `aws_apigatewayv2_route.this` usa um set de chaves e um par global de tipo e ID. A validação já impede CUSTOM sem ID, mas o padrão NONE sem ID vale para todo o conjunto. Alterar diretamente essa interface ou o destino da prova invade a responsabilidade da EP03-01.

## Matriz conferida nos controllers

UsersAPI dev `bd924fb`, em `src/FCG.Users.Api/Controllers`. CatalogAPI dev `9aad283`, em `src/FCG.Catalog.Api/Controllers`, incluindo `Catalog/JogosController.cs`. Health checks do catálogo em `src/FCG.Catalog.Api/Program.cs`. Cada linha corresponde a uma operação. No Gateway, substituir apenas `{id:guid}` por `{id}`. A restrição GUID permanece no ASP.NET.

| Origem | Método e caminho da API | Gateway | Responsabilidade da API |
| --- | --- | --- | --- |
| Users/Auth | `POST /api/v1/auth/login` | NONE | Validar credenciais |
| Users/Auth | `POST /api/v1/auth/refresh` | NONE | Validar refresh token |
| Users/Usuarios | `POST /api/v1/usuarios` | NONE | Cadastro |
| Catalog/Jogos | `GET /api/v1/jogos` | NONE | Listar |
| Catalog/Jogos | `GET /api/v1/jogos/{id:guid}` | NONE | Consultar |
| Users/Auth | `POST /api/v1/auth/logout` | CUSTOM | Logout autenticado |
| Users/Usuarios | `POST /api/v1/usuarios/administradores` | CUSTOM | Administrador |
| Users/Usuarios | `GET /api/v1/usuarios/{id:guid}` | CUSTOM | Titular ou administrador |
| Users/Usuarios | `PUT /api/v1/usuarios/{id:guid}` | CUSTOM | Titular ou administrador |
| Users/Usuarios | `PUT /api/v1/usuarios/{id:guid}/perfil` | CUSTOM | Administrador |
| Users/Usuarios | `DELETE /api/v1/usuarios/{id:guid}` | CUSTOM | Administrador |
| Catalog/Jogos | `POST /api/v1/jogos` | CUSTOM | Administrador |
| Catalog/Jogos | `PUT /api/v1/jogos/{id:guid}` | CUSTOM | Administrador |
| Catalog/Biblioteca | `GET /api/v1/biblioteca` | CUSTOM | Biblioteca do usuário |
| Catalog/Pedidos | `POST /api/v1/pedidos` | CUSTOM | Usuário e idempotência |
| Catalog/Pedidos | `GET /api/v1/pedidos/{id:guid}` | CUSTOM | Titular ou administrador |
| Users/Jwks | `GET /.well-known/jwks.json` | Fora | Chaves públicas, Lambda lê S3 |
| Users/Health | `GET /health` | Fora | Operação interna |
| Catalog/Program | `/health` | Fora | HealthChecks |
| Catalog/Program | `/health/live` | Fora | HealthChecks |

Os dois MapHealthChecks do catálogo não restringem explicitamente o verbo. GET é a sondagem prevista. Os dois caminhos /health pertencem a serviços diferentes. A rota de prova ANY /health é exclusiva do laboratório. Swagger, PaymentsAPI, Notifications Lambda e rotas internas ficam fora da matriz publicada.

## Contrato e dependências

```mermaid
flowchart TD
    A["HTTP API existente"] -->|"api_id e api_execution_arn"| B["jwt-authorizer"]
    B -->|"CUSTOM e authorizer_id"| C["11 rotas protegidas"]
    A --> C
    A --> D["5 exceções NONE"]
    C --> E["Integração privada existente"]
    D --> E
    E --> F["VPC Link e NLB"]
    F --> G["Roteamento Users e Catalog a confirmar"]
```

- `route_contract.tf` propõe `route_policies`, mapa por método e caminho. Sem tipo, exige CUSTOM com ID não vazio. NONE exige ID nulo e correspondência exata com uma das cinco exceções. Uma exceção também pode ser endurecida para CUSTOM. O mapa aceita subconjuntos, sem publicar entradas omitidas. Chaves desconhecidas são rejeitadas mesmo com ID. Um único ID é aceito por conjunto. O vínculo com a API vem da composição dos módulos.
- O modo legado é mutuamente exclusivo. A cópia usa `route_keys = []` por padrão. O root original passa explicitamente ANY / e ANY /health. A rota ANY /games/{proxy+} do teste legado só é aceita com autenticação. Não promover o backend de prova com essas rotas para o ambiente de negócio.
- O script substitui apenas na cópia o for_each por `local.routes`, usa `each.key` e os dois valores de `each.value`. Preserva `module.gateway.aws_apigatewayv2_route.this["MÉTODO /caminho"]` para chaves mantidas. Trocar uma chave cria outro endereço. Conferir o plano real antes da migração.
- O novo output `api_execution_arn` referencia diretamente a API, como `api_id`. Apenas as rotas dependem do retorno da JWT-05. Evitar depends_on entre módulos inteiros. As chaves do mapa são conhecidas antes de calcular IDs. `integration/main.tf` é uma composição de teste com dados fictícios, montada pelo script, sem root adicional para implantação.
- A Lambda autentica. Preservar Authorization até os serviços, inclusive nas rotas protegidas, sem confiar em headers de identidade. Não há mudança em JWT, perfis ou titularidade.

## CORS e integração privada

O estágio $default não é uma rota $default. A [documentação de CORS da HTTP API](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-cors.html) prevê preflight automático com Origin e Access-Control-Request-Method. Não criar OPTIONS genérico nem exigir JWT no preflight. A operação real segue a [seleção de rotas](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-develop-routes.html) e sua política.

O laboratório mantém GET e OPTIONS. A composição simulada acrescenta POST, PUT, DELETE e o header Idempotency-Key de pedidos, preservando authorization, content-type e x-request-id. Aprovar origens explícitas por ambiente. Validar preflight e chamada real separadamente. Reservar o segmento público GET /api/v1/jogos/{id} para consulta individual. Uma futura subrota literal como /jogos/interno também casaria com esse parâmetro no Gateway e exigirá revisão antes de entrar na API.

## Reprodução e evidências locais

A partir da raiz da Infra, com PowerShell 7.2+, Terraform 1.17.3, AWS 6.75.0 e .NET SDK 10.0.405. Reutilizar o ZIP da JWT-05 ou gerá-lo antes dos planos.

```powershell
pwsh -NoProfile -File scripts/empacotar-authorizer.ps1
terraform -chdir=terraform/modules/jwt-authorizer fmt -check -recursive
terraform -chdir=terraform/modules/jwt-authorizer init -backend=false -lockfile=readonly
terraform -chdir=terraform/modules/jwt-authorizer validate
terraform -chdir=terraform/modules/jwt-authorizer test
pwsh -NoProfile -File terraform/proposals/jwt-06/test.ps1
dotnet restore FCG.Infra.slnx --locked-mode
dotnet build FCG.Infra.slnx --no-restore
dotnet test FCG.Infra.slnx --no-build --no-restore
git diff --check
```

Na execução offline, restore com `--source "$HOME/.nuget/packages"`, init da JWT-05 com `-plugin-dir=../../../.lab/jwt05-mirror` e script da JWT-06 com `-Mirror terraform/modules/jwt-authorizer/.terraform/providers`. O espelho local foi usado com lock somente leitura. O script cria cópias descartáveis em .lab, sem estado compartilhado, executa fmt, init sem backend, validate e test nos dois diretórios e remove as cópias ao final. Apenas planos mock. Não apontar o root real para esta pasta.

| Suíte | Aprovados | Falhas |
| --- | ---: | ---: |
| Authorizer .NET | 105 | 0 |
| Messaging .NET | 5 | 0 |
| Terraform JWT-05 | 17 | 0 |
| Terraform JWT-06 | 19 | 0 |
| Regressão da EP03-01 | 2 | 0 |
| Total distinto | 148 | 0 |

Build sem erros ou avisos. Zero testes .NET ignorados. Baseline de 127 preservada, 19 novos e 2 preexistentes adicionais. A primeira tentativa de composição falhou na seleção do provider. O teste final passa o mock explicitamente. As 15 rejeições esperadas usam expect_failures. O plano integrado confere uma API, um Authorizer e 16 endereços únicos com os IDs corretos. A inspeção do JSON faz parte da verificação integrada, sem contar outro teste. O plano sem ciclos e a comparação dos endereços não demonstram ausência de recriação contra estado real.

## Riscos e encaminhamento para JWT-07

1. Aprovar com EP03-01 o novo contrato, a remoção dos defaults implícitos do módulo e o impacto em consumidores que omitem route_keys. Revisar usos legados fora da prova antes de adotar a lista restrita. O root de laboratório permanece intacto.
2. Reconciliar com EP03-02 e EP03-03 as rotas, origens, encaminhamento e propriedade dos recursos quando houver referências disponíveis. O listener da prova ainda não comprova entrega a dois serviços. Exigir roteamento privado por caminho e preservação de método, caminho e headers.
3. Antes de publicar, verificar se a composição usa o ID gerado para essa API e se a permissão de invocação está efetiva. Planejar a transição com auto_deploy e evitar janela de exposição. Conferir estado e rotas anteriores, inclusive catch-all. Em falha, manter as rotas bloqueadas.
4. Manter bloqueadores da JWT-05. Migrar IdentityModel, auditar dependências online, revisar IAM Academy, homologar S3 e HTTP 401/403/500, testar preflight e verificar titularidade e perfil nos serviços. Testar também caminhos desconhecidos e IDs inválidos. Nenhum desses resultados de AWS real foi presumido.

A JWT-06 fica validada como proposta local. Integração coletiva e implantação continuam pendentes. JWT-07 não iniciada.
