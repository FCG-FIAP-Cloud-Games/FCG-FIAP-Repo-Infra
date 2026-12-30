locals {
  public = [
    "POST /api/v1/auth/login",
    "POST /api/v1/auth/refresh",
    "POST /api/v1/usuarios",
    "GET /api/v1/jogos",
    "GET /api/v1/jogos/{id}",
  ]
  protected = [
    "POST /api/v1/auth/logout",
    "POST /api/v1/usuarios/administradores",
    "GET /api/v1/usuarios/{id}",
    "PUT /api/v1/usuarios/{id}",
    "PUT /api/v1/usuarios/{id}/perfil",
    "DELETE /api/v1/usuarios/{id}",
    "POST /api/v1/jogos",
    "PUT /api/v1/jogos/{id}",
    "GET /api/v1/biblioteca",
    "POST /api/v1/pedidos",
    "GET /api/v1/pedidos/{id}",
  ]
}

module "gateway" {
  source                     = "../.."
  name                       = "jwt06-test"
  vpc_link_subnet_ids        = ["subnet-11111111", "subnet-22222222"]
  vpc_link_security_group_id = "sg-11111111"
  backend_listener_arn       = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/net/test/1111111111111111/2222222222222222"
  cors_allow_methods         = ["GET", "POST", "PUT", "DELETE", "OPTIONS"]
  cors_allow_headers         = ["content-type", "authorization", "x-request-id", "idempotency-key"]
  route_keys                 = []
  route_policies = merge(
    { for key in local.public : key => { authorization_type = "NONE", authorizer_id = null } },
    { for key in local.protected : key => {
      authorization_type = module.jwt.authorization_type
      authorizer_id      = module.jwt.authorizer_id
    } }
  )
}

module "jwt" {
  source              = "../../../jwt-authorizer"
  api_id              = module.gateway.api_id
  api_execution_arn   = module.gateway.api_execution_arn
  function_name       = "jwt06-test"
  execution_role_arn  = "arn:aws:iam::123456789012:role/Authorizer"
  lambda_package_path = "jwt-authorizer.zip"
  jwks_bucket_mode    = "reuse"
  jwks_bucket_name    = "jwt06-test-jwks"
}

output "matrix" {
  value = {
    for key, mode in module.gateway.route_authorization_types : key => {
      mode = mode
      id   = module.gateway.route_authorizer_ids[key]
    }
  }
}
