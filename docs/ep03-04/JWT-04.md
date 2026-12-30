# JWT-04 — Autenticação na entrada do HTTP API

A classe `FCG.Gateway.Authorizer.Function` cria uma instância do provedor S3, do cache e do validador por instância Lambda. O evento REQUEST 2.0 é recebido em `JsonElement` pelo serializador oficial System.Text.Json da AWS. Assim, entradas repetidas em headers continuam detectáveis. Não armazenar o evento, o Bearer ou resultados de autorização entre invocações.

## Integração prevista

- Runtime `dotnet10`. Handler `FCG.Gateway.Authorizer::FCG.Gateway.Authorizer.Function::FunctionHandler`.
- REQUEST 2.0, respostas simples, TTL de decisão zero e sem identity sources explícitas para permitir o retorno direto de Unauthorized. Aplicar somente a rotas protegidas com autorização CUSTOM.
- JWT válido produz `{"isAuthorized":true}`. Credencial inválida produz `{"errorMessage":"Unauthorized"}`. As falhas de disponibilidade do JWKS e falhas internas encerram a invocação com erros sanitizados distintos.
- Manter o Bearer original para os serviços. Headers de identidade e perfil enviados pelo cliente não concedem acesso. As APIs continuam responsáveis por perfil e titularidade. A resposta positiva não transporta claims.
- Não habilitar logs de eventos ou serialização de diagnóstico com dados reais. Os registros da função contêm apenas as categorias jwt.invalid, jwks.unavailable ou jwt.internal_error.
- Verificar na AWS a tradução HTTP de 401, 403 e falhas operacionais, a invocação da função, a passagem do Bearer e o acesso ao S3. Os testes locais exercitam o serializador e transporte simulado. Ver [documentação da AWS](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-lambda-authorizer.html).

## Contrato e limites adicionais

Os valores de JwtOptions são fixos e validados na construção. O token precisa corresponder ao emissor FIAP.CloudGames e à audiência FIAP.CloudGames.Api. Apenas RS256 com kid confiável é aceito. A inspeção preliminar não autentica a requisição. O IdentityModel verifica a assinatura com a chave pública selecionada e aplica a validação de emissor, audiência e validade, com LifetimeValidator ligado ao TimeProvider. A tolerância inclusiva de 30 segundos vale para exp, nbf opcional e iat futuro. A rotação de chaves e as variáveis JWKS continuam conforme o [ADR](ADR-001-authorizer.md).

O perfil de entrada é mais restrito que um leitor JWT genérico. Estes limites correspondem ao formato produzido por ServicoTokenJwt e podem rejeitar variantes aceitas por outros validadores.

- Um único Authorization, Bearer sem distinção de caixa, um espaço e JWS compacto de até 8192 caracteres. Base64url canônico sem padding, JSON com profundidade máxima 16, sem propriedades duplicadas. Nomes de primeiro nível também não podem diferir apenas por caixa.
- Cabeçalho limitado a alg, kid e typ opcional igual a JWT. Não aceitar referências externas, certificados ou chaves embutidas.
- Claims escalares incluindo aud textual única, sub GUID não vazio, role exatamente Usuario ou Administrador e jti textual não vazio. Datas em segundos inteiros representáveis, iat positivo, exp posterior a iat por no máximo 900 segundos e nbf até exp.
- A simulação do emissor usa JwtSecurityToken com os mesmos campos e tipos da UsersAPI e RSA efêmera. Não houve teste com instância implantada.

## Dependências

Foi usada a família Microsoft IdentityModel 7.7.3 disponível localmente. O pacote de emissão System.IdentityModel.Tokens.Jwt fica restrito aos testes. O grafo 8.23.0 disponível localmente trazia Microsoft.Bcl.Cryptography 10.0.2 com alerta NU1903. Antes da implantação, revisar suporte e auditoria online e priorizar a linha atual com dependências corrigidas. O restore local com pacotes travados não substitui essa revisão.
