# UsersAPI no API Gateway

O módulo cria uma integração privada e nove rotas em uma **HTTP API existente**. O ambiente de mensageria e o EKS continuam independentes. Executar os testes deste diretório não implanta a API.

```text
HTTPS → HTTP API → VPC Link → listener interno → usersapi:8080
          │
          └─ nas seis rotas protegidas, validar o Bearer antes de encaminhar
```

## Conectar ao ambiente compartilhado

O [ambiente do EP03-01](../../environments/gateway/main.tf) já oferece a HTTP API e o VPC Link. O listener `aws_lb_listener.probe` encaminha para o serviço de teste na porta 32080. **Não use esse listener como destino de Users.** As rotas `ANY /` e `ANY /health` da prova permanecem independentes.

O exemplo abaixo usa as saídas do Gateway existente. A integração conjunta ainda precisa de um listener privado para Users e do autorizador da mesma API. Os nomes `aws_lb_listener.users` e `module.jwt_authorizer` ilustram essas duas dependências.

```hcl
module "gateway_users" {
  source          = "../../modules/gateway-users"
  api_id          = module.gateway.api_id
  vpc_link_id     = module.gateway.vpc_link_id
  listener_arn    = aws_lb_listener.users.arn
  authorizer_id   = module.jwt_authorizer.authorizer_id
  authorizer_type = module.jwt_authorizer.authorization_type
}
```

- **EP03-01** — Com o NLB interno, use um listener dedicado ou um destino que roteie por caminho. Confirme target group, regras de rede e acesso a `usersapi:8080` apenas pela rede privada. O módulo verifica o formato do ARN. O estágio `$default` publica automaticamente e dispensa o prefixo `/dev`.
- **EP03-04** — A proposta de Lambda Authorizer usa `CUSTOM`. Preserve o Bearer até a API. O emissor é `FIAP.CloudGames`, a audiência é `FIAP.CloudGames.Api` e o algoritmo é RS256. A opção `JWT` exige compatibilidade do emissor com a descoberta de chaves.
- **EP03-03** — O Catalog pode compartilhar o Gateway com suas próprias rotas. Registre as nove rotas de Users apenas neste módulo. Repeti-las em `route_keys` ou no mapa de políticas do autorizador criaria rotas duplicadas. Evite rotas genéricas que exponham caminhos internos.

O mapa `module.gateway_users.routes` mostra o método, caminho e autorização. Para um stage sem implantação automática, inclua as rotas e a integração na atualização do deployment compartilhado.

## Contrato HTTP

| Método e caminho | Gateway | Regra na UsersAPI |
|---|---|---|
| POST /api/v1/usuarios | Público | Cadastra usuário comum |
| POST /api/v1/auth/login | Público | Confere credenciais |
| POST /api/v1/auth/refresh | Público | Valida o refresh token no corpo |
| POST /api/v1/auth/logout | Bearer | Revoga as renovações do titular |
| GET e PUT /api/v1/usuarios/{id} | Bearer | Titular ou administrador |
| POST /api/v1/usuarios/administradores | Bearer | Administrador |
| PUT /api/v1/usuarios/{id}/perfil | Bearer | Administrador |
| DELETE /api/v1/usuarios/{id} | Bearer | Administrador |

O [mapeamento de integração privada](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-develop-integrations-private.html) remove o stage com `$request.path`. Exemplo com stage `dev` — `POST /dev/api/v1/auth/login` chega como `POST /api/v1/auth/login`. A integração mantém o corpo JSON e os cabeçalhos da aplicação, sem criar identidade a partir de cabeçalhos. A prova permite GET e OPTIONS. Antes de integrar clientes web, inclua POST, PUT e DELETE no CORS compartilhado, permitindo `Authorization`, `Content-Type` e `X-Correlation-ID` nas requisições e expondo `Location` e `X-Correlation-ID` nas respostas.

## Validar sem conta AWS

Com Terraform 1.11 ou superior (1.x), execute a partir da raiz da Infra.

```powershell
terraform -chdir=terraform/modules/gateway-users init -backend=false
terraform -chdir=terraform/modules/gateway-users fmt -check -recursive
terraform -chdir=terraform/modules/gateway-users validate
terraform -chdir=terraform/modules/gateway-users test
```

Os testes usam planos com provider simulado. Conferem a lista exata de rotas, vínculo com o listener e o autorizador, troca de JWT por CUSTOM e rejeição de entradas inválidas.

## Conferir após a implantação conjunta

1. Use a URL HTTPS do stage nos exemplos do README da UsersAPI. Confira cadastro (201), correlação e login (200).
2. Consulte o titular com o token emitido (200), sem token (401) e com outro titular (403). Confirme que o mesmo token funciona na rota protegida do Catalog acordada com o EP03-03.
3. Confirme que `/health`, `/swagger/index.html` e `/.well-known/jwks.json` ficam fora das rotas públicas de Users. Confira também que o backend não tem acesso público direto.
4. Guarde método, caminho, status e ID de correlação. Oculte credenciais, tokens e dados pessoais nas evidências.
