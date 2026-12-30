locals {
  public_routes = toset([
    "POST /api/v1/auth/login",
    "POST /api/v1/auth/refresh",
    "POST /api/v1/usuarios",
    "GET /api/v1/jogos",
    "GET /api/v1/jogos/{id}",
  ])
  protected_routes = toset([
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
  ])

  routes = var.route_policies != null ? var.route_policies : {
    for key in var.route_keys : key => {
      authorization_type = var.authorization_type
      authorizer_id      = var.authorizer_id
    }
  }
}

variable "route_policies" {
  description = "Políticas por route key. O modo legado fica restrito à prova da EP03-01."
  type = map(object({
    authorization_type = optional(string, "CUSTOM")
    authorizer_id      = optional(string)
  }))
  default = null

  validation {
    condition = var.route_policies == null ? alltrue([
      for key in var.route_keys : contains(["ANY /", "ANY /health"], key) || (
        key == "ANY /games/{proxy+}" && var.authorization_type != "NONE" && try(trimspace(var.authorizer_id) != "", false)
      )
      ]) : (
      length(var.route_keys) == 0 && var.authorization_type == "NONE" && var.authorizer_id == null
    )
    error_message = "Não misture políticas com o laboratório nem publique rotas de negócio pelo modo legado."
  }

  validation {
    condition = var.route_policies == null ? true : alltrue([
      for key, policy in var.route_policies : try(
        policy.authorization_type == "NONE" ?
        contains(local.public_routes, key) && policy.authorizer_id == null :
        policy.authorization_type == "CUSTOM" && contains(setunion(local.public_routes, local.protected_routes), key) &&
        can(regex("^[a-z0-9]+$", policy.authorizer_id)), false
      )
    ])
    error_message = "Use NONE sem ID apenas nas exceções aprovadas ou CUSTOM com ID válido em uma rota conhecida."
  }

  validation {
    condition = var.route_policies == null ? true : length(distinct([
      for policy in var.route_policies : try(policy.authorizer_id, null) if try(policy.authorizer_id != null, false)
    ])) <= 1
    error_message = "Todas as rotas protegidas devem usar o mesmo Lambda Authorizer."
  }
}

output "api_execution_arn" {
  value = aws_apigatewayv2_api.this.execution_arn
}

output "route_authorizer_ids" {
  value = { for key, route in aws_apigatewayv2_route.this : key => route.authorizer_id }
}
