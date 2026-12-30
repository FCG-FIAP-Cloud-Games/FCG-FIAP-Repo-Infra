mock_provider "aws" {
  override_during = plan
  mock_resource "aws_apigatewayv2_api" {
    defaults = {
      id            = "api123"
      execution_arn = "arn:aws:execute-api:us-east-1:123456789012:api123"
    }
  }
  mock_resource "aws_apigatewayv2_authorizer" {
    defaults = { id = "auth123" }
  }
}

variables {
  name                       = "jwt06"
  vpc_link_subnet_ids        = ["subnet-11111111", "subnet-22222222"]
  vpc_link_security_group_id = "sg-11111111"
  backend_listener_arn       = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/net/test/1111111111111111/2222222222222222"
}

run "empty_by_default" {
  command = plan
  assert {
    condition     = length(aws_apigatewayv2_route.this) == 0
    error_message = "Nenhuma exposição implícita."
  }
}

run "explicit_probe" {
  command = plan
  variables {
    route_keys = ["ANY /", "ANY /health"]
  }
  assert {
    condition     = length(aws_apigatewayv2_route.this) == 2 && aws_apigatewayv2_route.this["ANY /health"].authorization_type == "NONE" && aws_apigatewayv2_route.this["ANY /"].route_key == "ANY /"
    error_message = "Preserve os endereços da prova."
  }
}

run "custom_by_default" {
  command = plan
  variables {
    route_policies = { "POST /api/v1/pedidos" = { authorizer_id = "auth123" } }
  }
  assert {
    condition     = aws_apigatewayv2_route.this["POST /api/v1/pedidos"].authorization_type == "CUSTOM" && aws_apigatewayv2_route.this["POST /api/v1/pedidos"].authorizer_id == "auth123"
    error_message = "A ausência de tipo deve exigir CUSTOM."
  }
}

run "reject_missing_id" {
  command = plan
  variables {
    route_policies = { "POST /api/v1/pedidos" = {} }
  }
  expect_failures = [var.route_policies]
}

run "reject_blank_id" {
  command = plan
  variables {
    route_policies = { "GET /api/v1/biblioteca" = { authorizer_id = " " } }
  }
  expect_failures = [var.route_policies]
}

run "reject_downgrade" {
  command = plan
  variables {
    route_policies = { "POST /api/v1/auth/logout" = { authorization_type = "NONE" } }
  }
  expect_failures = [var.route_policies]
}

run "reject_wrong_method" {
  command = plan
  variables {
    route_policies = { "POST /api/v1/jogos" = { authorization_type = "NONE" } }
  }
  expect_failures = [var.route_policies]
}

run "reject_public_with_id" {
  command = plan
  variables {
    route_policies = { "GET /api/v1/jogos" = { authorization_type = "NONE", authorizer_id = "auth123" } }
  }
  expect_failures = [var.route_policies]
}

run "reject_native" {
  command = plan
  variables {
    route_policies = { "GET /api/v1/biblioteca" = { authorization_type = "JWT", authorizer_id = "auth123" } }
  }
  expect_failures = [var.route_policies]
}

run "reject_unknown" {
  command = plan
  variables {
    route_policies = { "GET /api/v1/payments" = { authorization_type = "NONE" } }
  }
  expect_failures = [var.route_policies]
}

run "reject_wildcard" {
  command = plan
  variables {
    route_policies = { "ANY /api/v1/{proxy+}" = { authorization_type = "NONE" } }
  }
  expect_failures = [var.route_policies]
}

run "reject_fallback" {
  command = plan
  variables {
    route_policies = { "$default" = { authorization_type = "NONE" } }
  }
  expect_failures = [var.route_policies]
}

run "reject_health" {
  command = plan
  variables {
    route_policies = { "GET /health" = { authorization_type = "NONE" } }
  }
  expect_failures = [var.route_policies]
}

run "reject_jwks" {
  command = plan
  variables {
    route_policies = { "GET /.well-known/jwks.json" = { authorization_type = "NONE" } }
  }
  expect_failures = [var.route_policies]
}

run "reject_mixed_ids" {
  command = plan
  variables {
    route_policies = { "POST /api/v1/pedidos" = { authorizer_id = "auth123" }, "GET /api/v1/biblioteca" = { authorizer_id = "auth456" } }
  }
  expect_failures = [var.route_policies]
}

run "reject_legacy" {
  command = plan
  variables {
    route_keys = ["POST /api/v1/pedidos"]
  }
  expect_failures = [var.route_policies]
}

run "reject_mixed" {
  command = plan
  variables {
    route_keys     = ["ANY /"]
    route_policies = { "GET /api/v1/jogos" = { authorization_type = "NONE" } }
  }
  expect_failures = [var.route_policies]
}

run "reject_options" {
  command = plan
  variables {
    route_policies = { "OPTIONS /{proxy+}" = { authorization_type = "NONE" } }
  }
  expect_failures = [var.route_policies]
}

run "integration" {
  providers = { aws = aws }
  command   = plan
  module {
    source = "./tests/integration"
  }
  assert {
    condition     = length(output.matrix) == 16 && alltrue([for key in local.public : output.matrix[key].mode == "NONE" && output.matrix[key].id == null]) && alltrue([for key in local.protected : output.matrix[key].mode == "CUSTOM" && output.matrix[key].id == "auth123"])
    error_message = "A matriz deve conter somente as cinco exceções e as onze operações vinculadas ao Authorizer."
  }
}
