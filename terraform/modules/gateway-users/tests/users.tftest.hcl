mock_provider "aws" {
  mock_resource "aws_apigatewayv2_integration" {
    override_during = plan
    defaults        = { id = "users123" }
  }
}

variables {
  api_id          = "api1234567"
  vpc_link_id     = "vpc123"
  listener_arn    = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/app/fcg/0123456789abcdef/0123456789abcdef"
  authorizer_id   = "auth123"
  authorizer_type = "JWT"
}

run "rotas_e_integracao_privada" {
  command = plan

  assert {
    condition = output.routes == {
      "POST /api/v1/usuarios"                 = "NONE"
      "POST /api/v1/auth/login"               = "NONE"
      "POST /api/v1/auth/refresh"             = "NONE"
      "POST /api/v1/auth/logout"              = "JWT"
      "GET /api/v1/usuarios/{id}"             = "JWT"
      "PUT /api/v1/usuarios/{id}"             = "JWT"
      "POST /api/v1/usuarios/administradores" = "JWT"
      "PUT /api/v1/usuarios/{id}/perfil"      = "JWT"
      "DELETE /api/v1/usuarios/{id}"          = "JWT"
    }
    error_message = "Exponha apenas as nove rotas do contrato, com a autorização de cada uma."
  }

  assert {
    condition = (
      aws_apigatewayv2_integration.users.api_id == var.api_id &&
      aws_apigatewayv2_integration.users.integration_type == "HTTP_PROXY" &&
      aws_apigatewayv2_integration.users.integration_method == "ANY" &&
      aws_apigatewayv2_integration.users.connection_type == "VPC_LINK" &&
      aws_apigatewayv2_integration.users.connection_id == var.vpc_link_id &&
      aws_apigatewayv2_integration.users.integration_uri == var.listener_arn &&
      aws_apigatewayv2_integration.users.request_parameters == tomap({ "overwrite:path" = "$request.path" })
    )
    error_message = "Use o listener privado pelo VPC Link e envie o caminho sem o stage."
  }

  assert {
    condition = alltrue([for key, route in aws_apigatewayv2_route.users :
      route.api_id == var.api_id && route.route_key == key && route.target == "integrations/users123" &&
      route.authorizer_id == (route.authorization_type == "NONE" ? null : var.authorizer_id)
    ])
    error_message = "Verifique o destino das rotas e o vínculo com o autorizador."
  }
}

run "lambda_authorizer" {
  command = plan
  variables {
    authorizer_type = "CUSTOM"
    listener_arn    = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/net/fcg/0123456789abcdef/0123456789abcdef"
  }

  assert {
    condition     = aws_apigatewayv2_integration.users.integration_uri == var.listener_arn
    error_message = "A integração deve usar o listener NLB reservado para Users."
  }

  assert {
    condition = alltrue([for key, route in aws_apigatewayv2_route.users :
      run.rotas_e_integracao_privada.routes[key] == "NONE" ?
      route.authorization_type == "NONE" && route.authorizer_id == null :
      route.authorization_type == "CUSTOM" && route.authorizer_id == var.authorizer_id
    ])
    error_message = "A troca do autorizador deve manter as mesmas rotas públicas e protegidas."
  }
}

run "recusa_rotas_sem_autorizacao" {
  command = plan
  variables {
    authorizer_type = "NONE"
    authorizer_id   = " "
  }
  expect_failures = [var.authorizer_type, var.authorizer_id]
}

run "recusa_endereco_direto_do_cluster" {
  command = plan
  variables {
    listener_arn = "http://usersapi:8080"
  }
  expect_failures = [var.listener_arn]
}
