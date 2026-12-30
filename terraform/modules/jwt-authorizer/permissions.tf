resource "aws_lambda_permission" "gateway" {
  region        = local.region
  statement_id  = "InvokeFromHttpAuthorizer"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.authorizer.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${var.api_execution_arn}/authorizers/${aws_apigatewayv2_authorizer.jwt.id}"
}

locals {
  execution_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadCurrentJwks"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${local.bucket_arn}/${var.jwks_object_key}"
      },
      {
        Sid      = "WriteFunctionLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:${local.region}:${local.account_id}:log-group:${local.log_group_name}:log-stream:*"
      }
    ]
  })
}

resource "aws_iam_role_policy" "authorizer" {
  count  = var.manage_role_policy ? 1 : 0
  name   = "${var.function_name}-jwks-read-logs"
  role   = reverse(split("/", var.execution_role_arn))[0]
  policy = local.execution_policy
}
