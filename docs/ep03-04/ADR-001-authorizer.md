# ADR-EP03-04-001 — Distribuição de chaves do Lambda Authorizer

**Estado** — aprovado para desenvolvimento local, com implantação sujeita à decisão do grupo. [Issue #93](https://github.com/gapima/FCG/issues/93) e [contrato #51](https://github.com/gapima/FCG/issues/51).

## Decisão

A UsersAPI mantém a chave privada e emite JWT RS256 com issuer `FIAP.CloudGames`, audience `FIAP.CloudGames.Api`, acesso de 15 minutos e tolerância de 30 segundos. A renovação de sete dias continua no Users. O issuer textual e a ausência de descoberta OIDC motivam o uso de Lambda REQUEST em .NET 10 no HTTP API v2 existente. A opção nativa exigiria rever o emissor. Assumimos o custo de invocação e a manutenção da função para preservar o contrato.

A JWT-03 entrega uma biblioteca e testes isolados. O handler, leitura do Bearer e validação do JWT pertencem à JWT-04. A proposta usa payload 2.0, respostas simples e TTL de decisões zero. Homologar o retorno de 401 para credenciais inválidas com leitura direta do header e sem identity source explícita. As APIs continuam validando o Bearer e decidindo perfil e titularidade (403).

## Origem e operação

Um publicador autorizado deverá obter o conjunto público da UsersAPI por canal autenticado, verificar a origem, conferir as chaves e publicar o documento completo em objeto S3 privado versionado por ambiente. A escrita permite alterar a confiança e deve ficar segregada da execução. Bloquear acesso público, exigir TLS, conceder à função somente `s3:GetObject` sobre o objeto atual e as permissões operacionais de logs. Nenhuma publicação, criação de bucket ou alteração de IAM faz parte desta entrega.

O provedor faz um único GET HTTPS por tentativa no endpoint regional comercial do S3, com assinatura pelo `SigV4SigningHandler` do SDK oficial e credenciais do ambiente Lambda. Redirecionamentos são recusados. O caminho admite segmentos ASCII simples e o nome do bucket não admite pontos. A função pode operar sem conectividade com o EKS. Uma configuração local de chaves exigiria nova implantação na rotação. Consultar o JWKS do cluster diretamente exigiria resolver a rede privada e a confiança no transporte.

| Variável | Padrão |
| --- | --- |
| `JWKS_BUCKET` | obrigatório |
| `JWKS_OBJECT_KEY` | obrigatório, por exemplo `jwks/current.json` |
| `JWKS_REGION` | `AWS_REGION` |
| `JWKS_REFRESH_SECONDS` | 60 |
| `JWKS_MAX_AGE_SECONDS` | 900 |
| `JWKS_MIN_RETRY_SECONDS` | 5 |
| `JWKS_TIMEOUT_MS` | 2000 |
| `JWKS_MAX_BYTES` | 65536, teto fixo |
| `JWKS_MAX_KEYS` | 10, teto fixo |

Na composição futura, chamar `JwksOptions.FromEnvironment()` uma vez e reutilizar o mesmo provedor e cache por ambiente de execução. Usar `TimeProvider.System` em operação. A resolução aceita apenas o identificador da chave. O documento segue o perfil fechado do Users, com raiz `keys` e campos públicos `kid`, `kty`, `alg`, `use`, `n` e `e`. A importação RSA exige 2048 bits ou mais. Campos extras, duplicados, privados ou referências externas invalidam todo o conjunto.

## Cache e rotação

O cache serializa as consultas por instância e substitui o conjunto imutável somente após validação integral. A primeira invocação carrega as chaves. A atualização acontece sob demanda por idade ou ausência de kid, respeitando o intervalo global entre tentativas. Uma falha conserva o conjunto anterior até a validade máxima original. Uma consulta lenta pode atrasar outras chamadas na mesma instância.

- Resultado público em SPKI Base64 permite validar a assinatura na JWT-04.
- Resultado nulo indica identificador inválido ou ausente no conjunto confiável.
- `JwksUnavailableException` indica indisponibilidade sem chave utilizável. Bloquear o acesso e distinguir essa situação de uma credencial inválida.
- A métrica local `jwks.refresh` usa apenas os resultados success, invalid e unavailable. A configuração de exportação permanece pendente.

Na rotação planejada, publicar a chave nova com kid inédito ao lado da antiga, confirmar propagação em todos os validadores e só então mudar a assinatura. Conservar a anterior por pelo menos 930 segundos após sua última emissão, com margem operacional. Confirmar que os validadores atualizaram antes de encerrar a transição. Uma reversão deve preservar as chaves de tokens ainda válidos. Nunca restaurar uma chave comprometida. Em emergência, interromper o tráfego protegido até garantir a remoção e a invalidação dos caches em todas as instâncias. O cache pode manter confiança por até 900 segundos mesmo após remoção na origem.

## Aprovações pendentes

- EP03-01 deve alinhar autorização CUSTOM por rota, exceções públicas explícitas, saída do ARN de execução, TLS e preservação do Authorization.
- EP03-02 deve confirmar origem autenticada, publicação, persistência das chaves no EKS e suporte à sobreposição de chaves no bootstrap de demonstração.
- EP03-03 deve confirmar integração das rotas protegidas, idempotência e correlação.
- O grupo deve aprovar bucket, custos, permissões Academy, runtime, procedimento emergencial e homologação de 401, 403 e 5xx.

## Verificação local

Executar `dotnet test tests/FCG.Gateway.Authorizer.UnitTests`. Os testes geram RSA efêmera em memória e interceptam a requisição assinada em um transporte HTTP local sem rede. Eles não comprovam aceitação da assinatura pelo S3, DNS, IAM, Moto ou comportamento do Gateway.

Referências da AWS — [Lambda Authorizers](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-lambda-authorizer.html), [JWT Authorizers](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-jwt-authorizer.html) e [GetObject](https://docs.aws.amazon.com/AmazonS3/latest/API/API_GetObject.html).
