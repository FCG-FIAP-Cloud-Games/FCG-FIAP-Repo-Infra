terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75.0"
    }
  }
}

locals {
  public_routes = toset([
    "POST /api/v1/usuarios",
    "POST /api/v1/auth/login",
    "POST /api/v1/auth/refresh",
  ])

  # A UsersAPI verifica o titular e o perfil de administrador após validar o JWT.
  protected_routes = toset([
    "POST /api/v1/auth/logout",
    "GET /api/v1/usuarios/{id}",
    "PUT /api/v1/usuarios/{id}",
    "POST /api/v1/usuarios/administradores",
    "PUT /api/v1/usuarios/{id}/perfil",
    "DELETE /api/v1/usuarios/{id}",
  ])
}

resource "aws_apigatewayv2_integration" "users" {
  api_id                 = var.api_id
  integration_type       = "HTTP_PROXY"
  integration_method     = "ANY"
  integration_uri        = var.listener_arn
  connection_type        = "VPC_LINK"
  connection_id          = var.vpc_link_id
  payload_format_version = "1.0"

  # Remove o nome do stage sem alterar o prefixo /api/v1 da aplicação.
  request_parameters = {
    "overwrite:path" = "$request.path"
  }
}

resource "aws_apigatewayv2_route" "users" {
  for_each = setunion(local.public_routes, local.protected_routes)

  api_id             = var.api_id
  route_key          = each.key
  target             = "integrations/${aws_apigatewayv2_integration.users.id}"
  authorization_type = contains(local.public_routes, each.key) ? "NONE" : var.authorizer_type
  authorizer_id      = contains(local.public_routes, each.key) ? null : var.authorizer_id
}
