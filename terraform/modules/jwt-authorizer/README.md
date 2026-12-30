# JWT-05 • Lambda Authorizer da HTTP API

Módulo independente do EP03-04, issue #93. Declara uma função .NET 10 x86_64 de 256 MB com timeout de 5 s e um Authorizer REQUEST 2.0 com Simple Responses. O TTL de decisões é zero. A omissão de `identity_sources` permite ao handler tratar a ausência de Authorization e devolver Unauthorized conforme JWT-04. Os códigos HTTP ainda dependem de homologação.

## Empacotamento e testes locais

Na raiz da Infra, use PowerShell 7.2+, SDK .NET 10 e Terraform >= 1.11 e < 2. O lock fixa o provider AWS 6.75.0.

```powershell
pwsh -NoProfile -File ./scripts/empacotar-authorizer.ps1
$module = 'terraform/modules/jwt-authorizer'
terraform "-chdir=$module" fmt -check -recursive
terraform "-chdir=$module" init -backend=false -lockfile=readonly
terraform "-chdir=$module" validate
terraform "-chdir=$module" test
```

O script restaura em modo bloqueado, publica Release e verifica runtime, dependências e método público de entrada. O ZIP local `.lab/jwt-authorizer.zip` contém as DLLs e metadados na raiz. O SHA-256 em Base64 deve coincidir com `source_code_hash` calculado por `filebase64sha256`. Preserve o mesmo artefato entre plano e implantação. Não versione o ZIP.

Handler configurado em `main.tf` e verificado no empacotamento

```text
FCG.Gateway.Authorizer::FCG.Gateway.Authorizer.Function::FunctionHandler
```

Os testes usam esse ZIP, provider simulado e somente planos. Sem rede, passe `-PackageSource "$HOME/.nuget/packages"` ao script se o cache estiver completo e acrescente `-plugin-dir=<espelho-local>` ao init com pacote verificado contra o lock. A execução offline não audita vulnerabilidades.

## Contrato com EP03-01

O root futuro deve receber da frente do Gateway o ID e o execution ARN da mesma HTTP API, sem estágio. Alinhar a exposição do ARN em `private-http-api` antes da integração. Configurar o provider na conta prevista, com `allowed_account_ids`. O módulo deriva região e conta do ARN comercial. Não cria Gateway, integração ou rota.

| Entrada obrigatória | Valor |
| --- | --- |
| api_id, api_execution_arn | ID e arn:aws:execute-api:REGIAO:CONTA:ID |
| function_name | Nome da função e do Authorizer |
| lambda_package_path | Caminho absoluto ou relativo ao root que executa Terraform |
| execution_role_arn | Role existente da conta da API com confiança em lambda.amazonaws.com |
| jwks_bucket_mode | Escolha explícita entre `create` e `reuse` |
| jwks_bucket_name | Nome regional sem pontos, na região da API |

| Entrada opcional | Padrão |
| --- | --- |
| manage_role_policy | false, política administrada externamente |
| jwks_object_key | jwks/current.json |
| log_retention_days | 14 |
| jwks_settings | refresh_seconds 60, max_age_seconds 900, min_retry_seconds 5, timeout_ms 2000, max_bytes 65536, max_keys 10 |

As configurações chegam à função como JWKS_BUCKET, JWKS_OBJECT_KEY, JWKS_REGION e atributos de jwks_settings em maiúsculas com prefixo JWKS_. Não fornecer segredos.

Na JWT-06, o proprietário das rotas poderá consumir `authorizer_id` e `authorization_type` (CUSTOM) apenas nas rotas protegidas aprovadas. Manter públicas as demais e evitar dependência circular entre criação da API e configuração das rotas. A autorização de negócio permanece nos serviços.

Os outputs `lambda_function_arn`, `lambda_function_name` e `log_group_name` identificam a execução. `jwks_bucket_name` e `jwks_object_key` identificam o destino do publicador. `execution_policy_json` contém as permissões mínimas para revisão pelo administrador.

## IAM e AWS Academy

- A permissão da função concede lambda:InvokeFunction a apigateway.amazonaws.com apenas para o execution ARN acrescido de `/authorizers/<id>`.
- A role precisa de s3:GetObject no objeto exato e logs:CreateLogStream e logs:PutLogEvents nos streams de `/aws/lambda/<function_name>`. Terraform cria o grupo. Não há concessão de escrita ou listagem S3.
- Por padrão, o administrador instala a política antes da implantação. Somente em role dedicada e autorizada use `manage_role_policy = true` para gerir a política inline. Revisar permissões efetivas, inclusive políticas herdadas ou de recurso. Bloquear a implantação se a role puder escrever no bucket.
- Verificar iam:PassRole para o executor e autorização de gerenciamento de Lambda, Gateway, logs e, conforme o modo, S3 e política inline. Não há criação de role. Uma LabRole ampla ou sem confiança adequada exige intervenção do administrador.

## Publicação e rotação

Em `create`, o bucket dedicado tem bloqueio público integral, versionamento, SSE-S3 AES256, negação de transporte inseguro e force_destroy desativado. Em `reuse`, o módulo não lê nem gerencia o bucket. Exigir do proprietário evidência dos mesmos controles, região, titularidade e isolamento do caminho. Trocar o modo exige revisão prévia da propriedade e migração de estado.

1. Reservar um caminho exclusivo. Um publicador separado e autorizado deve obter da UsersAPI, por canal autenticado, somente o JWKS público validado. Conferir RSA RS256, tamanho mínimo de 2048 bits, kids únicos, até 10 chaves e 64 KiB. Nunca enviar chaves privadas. Na primeira gravação exigir ausência do objeto. O módulo não publica conteúdo.
2. Confirmar versão e leitura pela função antes de ativar rotas. Em atualizações, condicionar a escrita à versão corrente via ETag para evitar conflitos. Nunca substituir objetos compartilhados.
3. Publicar a chave nova com kid inédito junto à anterior. Verificar propagação por leituras sob demanda antes de mudar a emissão. Manter a anterior por pelo menos 15 minutos e 30 segundos após a última emissão com ela, mais margem operacional. A atualização de 60 s depende de invocações.

## Operação e rollback

Monitorar erros, duração e falhas de leitura sem registrar eventos completos, JWTs ou credenciais. Sem conjunto confiável a função deve falhar fechada. Uma atualização inválida pode manter o conjunto anterior até o limite de idade de 900 s.

Para reverter código, selecionar o ZIP anterior verificado e revisar o plano e o hash. Para reverter publicação, o publicador deve recuperar uma versão confiável e compatível com os tokens vigentes e republicá-la como atual. Confirmar leitura após renovação do cache. Em comprometimento, interromper tráfego afetado e invalidar caches antes da retomada. Não restaurar material comprometido nem tornar rotas públicas.

## Bloqueadores de implantação

- Migrar Microsoft IdentityModel para versão suportada e concluir auditoria online de vulnerabilidades.
- Homologar S3 real com assinatura, TLS, IAM, rotação e falhas de leitura.
- Homologar HTTP 401, 403 e 500 no Gateway integrado, além do caminho autorizado.
- Obter aprovação coletiva das interfaces Terraform, da divisão de propriedade das rotas e dos acessos disponíveis na AWS Academy.
