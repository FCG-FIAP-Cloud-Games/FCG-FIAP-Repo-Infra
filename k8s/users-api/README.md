# Users no Kubernetes local

Siga o [guia de execução](../../README.md) a partir da raiz. O [manifesto](users-api-deployment.yml) monta o volume persistente `users-jwt-pvc` em `/data` para preservar o par de chaves RSA entre reinícios. A estratégia Recreate evita dois pods escrevendo no volume ao mesmo tempo.

Em Development, a demonstração usa o host postgres e o banco fcg_users_demo. O script [de inicialização](../init-db/01-create-databases.sh) cria os bancos na primeira inicialização do volume. A API aplica as migrações e prepara as chaves. Trocar a senha em um arquivo local não altera usuários de um banco já inicializado.

A rota /health confirma que a API responde. Para verificar a chave pública, com o encaminhamento de portas ativo, consulte http://localhost:5088/.well-known/jwks.json e confira a presença de uma chave com identificador (kid). A chave privada fica no Users. O [Catalog](../catalog-api/README.md) consulta apenas a parte pública.
