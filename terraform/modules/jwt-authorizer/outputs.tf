output "authorizer_id" {
  value = aws_apigatewayv2_authorizer.jwt.id
}

output "authorization_type" {
  value = "CUSTOM"
}

output "lambda_function_arn" {
  value = aws_lambda_function.authorizer.arn
}

output "lambda_function_name" {
  value = aws_lambda_function.authorizer.function_name
}

output "jwks_bucket_name" {
  value = var.jwks_bucket_name
}

output "jwks_object_key" {
  value = var.jwks_object_key
}

output "log_group_name" {
  value = aws_cloudwatch_log_group.authorizer.name
}

output "execution_policy_json" {
  value = local.execution_policy
}
