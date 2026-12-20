variable "enable_probe" {
  type    = bool
  default = false
  validation {
    condition     = !var.enable_probe || (var.environment == "lab" && (var.manage_iam || var.probe_role_arn != null))
    error_message = "A prova exige ambiente lab e uma role existente ou manage_iam."
  }
}

variable "probe_role_arn" {
  description = "Role de execução existente para laboratório restrito."
  type        = string
  default     = null
  validation {
    condition     = var.probe_role_arn == null ? true : can(regex("^arn:aws:iam::${var.account_id}:role/.+$", var.probe_role_arn))
    error_message = "Use uma role IAM da própria conta, não o ARN temporário STS."
  }
}

locals {
  probe_name  = "${local.prefix}-sqs-probe"
  package     = "${path.module}/../../../.lab/queue-probe.zip"
  create_role = var.enable_probe && var.manage_iam && var.probe_role_arn == null
}

resource "aws_cloudwatch_log_group" "probe" {
  count             = var.enable_probe ? 1 : 0
  name              = "/aws/lambda/${local.probe_name}"
  retention_in_days = 3
  depends_on        = [terraform_data.scope]
}

resource "aws_iam_role" "probe" {
  count = local.create_role ? 1 : 0
  name  = local.probe_name
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
  depends_on = [terraform_data.scope]
}

resource "aws_iam_role_policy" "probe" {
  count = local.create_role ? 1 : 0
  name  = "consume-and-log"
  role  = aws_iam_role.probe[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = local.consume, Resource = aws_sqs_queue.consumer[local.probe_queue].arn },
      { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.probe[0].arn}:*" }
    ]
  })
}

resource "aws_lambda_function" "probe" {
  count            = var.enable_probe ? 1 : 0
  function_name    = local.probe_name
  role             = var.probe_role_arn != null ? var.probe_role_arn : aws_iam_role.probe[0].arn
  handler          = "FCG.QueueProbe::FCG.QueueProbe.Function::Handle"
  runtime          = "dotnet10"
  filename         = local.package
  source_code_hash = try(filebase64sha256(local.package), null)
  lifecycle {
    precondition {
      condition     = fileexists(local.package)
      error_message = "Execute scripts/empacotar-prova.ps1 antes de habilitar a Lambda."
    }
  }
  timeout     = 5
  memory_size = 256
  depends_on  = [aws_iam_role_policy.probe, aws_cloudwatch_log_group.probe]
}

resource "aws_lambda_event_source_mapping" "probe" {
  count                   = var.enable_probe ? 1 : 0
  event_source_arn        = aws_sqs_queue.consumer[local.probe_queue].arn
  function_name           = aws_lambda_function.probe[0].arn
  batch_size              = 1
  function_response_types = ["ReportBatchItemFailures"]
}
