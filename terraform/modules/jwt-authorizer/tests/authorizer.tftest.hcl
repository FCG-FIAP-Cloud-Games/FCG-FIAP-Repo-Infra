mock_provider "aws" {
  override_during = plan
  mock_resource "aws_lambda_function" {
    defaults = {
      arn        = "arn:aws:lambda:us-east-1:123456789012:function:fcg-test-jwt"
      invoke_arn = "arn:aws:apigateway:us-east-1:lambda:path/2015-03-31/functions/arn:aws:lambda:us-east-1:123456789012:function:fcg-test-jwt/invocations"
    }
  }
  mock_resource "aws_apigatewayv2_authorizer" {
    defaults = { id = "auth123" }
  }
  mock_resource "aws_s3_bucket" {
    defaults = { id = "fcg-test-jwks" }
  }
}

variables {
  api_id              = "api123"
  api_execution_arn   = "arn:aws:execute-api:us-east-1:123456789012:api123"
  execution_role_arn  = "arn:aws:iam::123456789012:role/lab/Authorizer"
  function_name       = "fcg-test-jwt"
  lambda_package_path = "../../../.lab/jwt-authorizer.zip"
  jwks_bucket_mode    = "create"
  jwks_bucket_name    = "fcg-test-jwks"
}

run "lambda_and_authorizer" {
  command = plan

  assert {
    condition = (
      aws_lambda_function.authorizer.runtime == "dotnet10" &&
      aws_lambda_function.authorizer.handler == "FCG.Gateway.Authorizer::FCG.Gateway.Authorizer.Function::FunctionHandler" &&
      aws_lambda_function.authorizer.memory_size == 256 && aws_lambda_function.authorizer.timeout == 5 &&
      one(aws_lambda_function.authorizer.architectures) == "x86_64" &&
      aws_lambda_function.authorizer.role == var.execution_role_arn &&
      aws_lambda_function.authorizer.source_code_hash == filebase64sha256(var.lambda_package_path) &&
      aws_cloudwatch_log_group.authorizer.retention_in_days == 14
    )
    error_message = "Pacote ou runtime divergente."
  }

  assert {
    condition = (
      aws_apigatewayv2_authorizer.jwt.api_id == var.api_id &&
      aws_apigatewayv2_authorizer.jwt.authorizer_type == "REQUEST" &&
      aws_apigatewayv2_authorizer.jwt.authorizer_uri == aws_lambda_function.authorizer.invoke_arn &&
      aws_apigatewayv2_authorizer.jwt.authorizer_payload_format_version == "2.0" &&
      aws_apigatewayv2_authorizer.jwt.enable_simple_responses &&
      aws_apigatewayv2_authorizer.jwt.authorizer_result_ttl_in_seconds == 0 &&
      coalesce(try(length(aws_apigatewayv2_authorizer.jwt.identity_sources), 0), 0) == 0
    )
    error_message = "Manter REQUEST 2.0 sem cache e sem identity sources."
  }

  assert {
    condition = (
      output.authorizer_id == "auth123" && output.authorization_type == "CUSTOM" &&
      output.lambda_function_arn == "arn:aws:lambda:us-east-1:123456789012:function:fcg-test-jwt" &&
      output.lambda_function_name == var.function_name && output.log_group_name == "/aws/lambda/fcg-test-jwt" &&
      output.jwks_bucket_name == var.jwks_bucket_name && output.jwks_object_key == "jwks/current.json"
    )
    error_message = "Outputs incompatíveis com o Gateway."
  }
  assert {
    condition = aws_lambda_function.authorizer.environment[0].variables == tomap({
      JWKS_BUCKET            = "fcg-test-jwks", JWKS_REGION = "us-east-1", JWKS_OBJECT_KEY = "jwks/current.json",
      JWKS_TIMEOUT_MS        = "2000", JWKS_MAX_BYTES = "65536", JWKS_MAX_KEYS = "10",
      JWKS_MIN_RETRY_SECONDS = "5", JWKS_REFRESH_SECONDS = "60", JWKS_MAX_AGE_SECONDS = "900"
    })
    error_message = "Configuração de ambiente incompatível com a JWT-03."
  }
}

run "least_privilege" {
  command = plan
  assert {
    condition = (
      length(aws_iam_role_policy.authorizer) == 0 &&
      aws_lambda_permission.gateway.action == "lambda:InvokeFunction" &&
      aws_lambda_permission.gateway.function_name == var.function_name &&
      aws_lambda_permission.gateway.principal == "apigateway.amazonaws.com" &&
      aws_lambda_permission.gateway.source_arn == "arn:aws:execute-api:us-east-1:123456789012:api123/authorizers/auth123"
    )
    error_message = "Apenas o Authorizer vinculado pode invocar a função por esta permissão."
  }
  assert {
    condition = jsondecode(output.execution_policy_json).Statement == [
      { Sid = "ReadCurrentJwks", Effect = "Allow", Action = ["s3:GetObject"], Resource = "arn:aws:s3:::fcg-test-jwks/jwks/current.json" },
      { Sid = "WriteFunctionLogs", Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "arn:aws:logs:us-east-1:123456789012:log-group:/aws/lambda/fcg-test-jwt:log-stream:*" }
    ]
    error_message = "Política excede leitura do JWKS e escrita nos streams da função."
  }
}

run "private_storage" {
  command = plan
  assert {
    condition = (
      aws_s3_bucket.jwks[0].bucket == var.jwks_bucket_name && !aws_s3_bucket.jwks[0].force_destroy &&
      aws_s3_bucket_public_access_block.jwks[0].block_public_acls &&
      aws_s3_bucket_public_access_block.jwks[0].ignore_public_acls &&
      aws_s3_bucket_public_access_block.jwks[0].block_public_policy &&
      aws_s3_bucket_public_access_block.jwks[0].restrict_public_buckets &&
      aws_s3_bucket_versioning.jwks[0].versioning_configuration[0].status == "Enabled" &&
      one(one(aws_s3_bucket_server_side_encryption_configuration.jwks[0].rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    )
    error_message = "Bucket deve ser privado, versionado e criptografado."
  }
  assert {
    condition = one(jsondecode(aws_s3_bucket_policy.tls[0].policy).Statement) == {
      Sid       = "DenyInsecureTransport", Effect = "Deny", Principal = "*", Action = "s3:*",
      Resource  = ["arn:aws:s3:::fcg-test-jwks", "arn:aws:s3:::fcg-test-jwks/*"],
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }
    error_message = "Exigir TLS para bucket e objetos."
  }
}

run "reuse_and_explicit_policy" {
  command = plan
  variables {
    jwks_bucket_mode   = "reuse"
    jwks_bucket_name   = "fcg-shared-test"
    jwks_object_key    = "team/public.json"
    manage_role_policy = true
    log_retention_days = 30
    jwks_settings      = { timeout_ms = 1100 }
  }
  assert {
    condition = (
      length(aws_s3_bucket.jwks) + length(aws_s3_bucket_versioning.jwks) +
      length(aws_s3_bucket_public_access_block.jwks) + length(aws_s3_bucket_policy.tls) +
      length(aws_s3_bucket_server_side_encryption_configuration.jwks) == 0 &&
      aws_iam_role_policy.authorizer[0].role == "Authorizer" &&
      jsondecode(aws_iam_role_policy.authorizer[0].policy).Statement[0].Resource == "arn:aws:s3:::fcg-shared-test/team/public.json" &&
      aws_cloudwatch_log_group.authorizer.retention_in_days == 30 &&
      aws_lambda_function.authorizer.environment[0].variables.JWKS_TIMEOUT_MS == "1100"
    )
    error_message = "Reuso não deve administrar o bucket existente."
  }
}

run "reject_mode" {
  command = plan
  variables {
    jwks_bucket_mode = "auto"
  }
  expect_failures = [var.jwks_bucket_mode]
}

run "reject_bucket" {
  command = plan
  variables {
    jwks_bucket_name = "other.bucket"
  }
  expect_failures = [var.jwks_bucket_name]
}

run "reject_key" {
  command = plan
  variables {
    jwks_object_key = "jwks/*"
  }
  expect_failures = [var.jwks_object_key]
}

run "reject_relative" {
  command = plan
  variables {
    jwks_object_key = "jwks/../current.json"
  }
  expect_failures = [var.jwks_object_key]
}

run "reject_retention" {
  command = plan
  variables {
    log_retention_days = 0
  }
  expect_failures = [var.log_retention_days]
}

run "reject_role" {
  command = plan
  variables {
    execution_role_arn = "arn:aws:iam::999999999999:role/Test"
  }
  expect_failures = [var.execution_role_arn]
}

run "reject_gateway" {
  command = plan
  variables {
    api_execution_arn = "arn:aws:execute-api:us-east-1:123456789012:other"
  }
  expect_failures = [var.api_execution_arn]
}

run "reject_size" {
  command = plan
  variables {
    jwks_settings = { max_bytes = 65537 }
  }
  expect_failures = [var.jwks_settings]
}

run "reject_keys" {
  command = plan
  variables {
    jwks_settings = { max_keys = 11 }
  }
  expect_failures = [var.jwks_settings]
}

run "reject_timeout" {
  command = plan
  variables {
    jwks_settings = { timeout_ms = 5000 }
  }
  expect_failures = [var.jwks_settings]
}

run "reject_age" {
  command = plan
  variables {
    jwks_settings = { max_age_seconds = 60 }
  }
  expect_failures = [var.jwks_settings]
}

run "reject_name" {
  command = plan
  variables {
    function_name = "invalid name"
  }
  expect_failures = [var.function_name]
}

run "reject_package" {
  command = plan
  variables {
    lambda_package_path = "missing.zip"
  }
  expect_failures = [var.lambda_package_path]
}
