# Catalog e as chaves públicas do Users

No [Kubernetes local](catalog-api-deployment.yml), o Catalog consulta `http://usersapi:8080/.well-known/jwks.json` e mantém as chaves públicas em cache. O [Users](../users-api/README.md) conserva a chave privada no próprio volume. Nenhuma cópia manual é necessária.

O endpoint `/health/live` indica que o processo responde. Já `/health` aguarda uma chave válida. Se o Catalog demorar a ficar pronto, confira o serviço Users e o endereço JWKS antes de investigar tokens individuais.

No [Compose](../../docker-compose/docker-compose.yml), o Catalog lê o arquivo público pelo volume `jwt-publica` em modo somente leitura. Preserve uma única fonte de chaves por ambiente. A URL interna em HTTP é específica do laboratório local.
