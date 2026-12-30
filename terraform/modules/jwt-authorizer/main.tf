locals {
  region         = try(split(":", var.api_execution_arn)[3], "")
  account_id     = try(split(":", var.api_execution_arn)[4], "")
  create_bucket  = var.jwks_bucket_mode == "create"
  bucket_arn     = "arn:aws:s3:::${var.jwks_bucket_name}"
  log_group_name = "/aws/lambda/${var.function_name}"
}

resource "aws_cloudwatch_log_group" "authorizer" {
  region            = local.region
  name              = local.log_group_name
  retention_in_days = var.log_retention_days
}

resource "aws_lambda_function" "authorizer" {
  region           = local.region
  function_name    = var.function_name
  role             = var.execution_role_arn
  runtime          = "dotnet10"
  handler          = "FCG.Gateway.Authorizer::FCG.Gateway.Authorizer.Function::FunctionHandler"
  architectures    = ["x86_64"]
  memory_size      = 256
  timeout          = 5
  filename         = var.lambda_package_path
  source_code_hash = filebase64sha256(var.lambda_package_path)

  environment {
    variables = merge({
      JWKS_BUCKET     = var.jwks_bucket_name
      JWKS_OBJECT_KEY = var.jwks_object_key
      JWKS_REGION     = local.region
    }, { for key, value in var.jwks_settings : "JWKS_${upper(key)}" => tostring(value) })
  }

  depends_on = [aws_cloudwatch_log_group.authorizer, aws_iam_role_policy.authorizer, aws_s3_bucket_policy.tls]
}

resource "aws_apigatewayv2_authorizer" "jwt" {
  region                            = local.region
  api_id                            = var.api_id
  name                              = var.function_name
  authorizer_type                   = "REQUEST"
  authorizer_uri                    = aws_lambda_function.authorizer.invoke_arn
  authorizer_payload_format_version = "2.0"
  enable_simple_responses           = true
  authorizer_result_ttl_in_seconds  = 0
  # Sem identity_sources para o retorno direto de Unauthorized.
}
