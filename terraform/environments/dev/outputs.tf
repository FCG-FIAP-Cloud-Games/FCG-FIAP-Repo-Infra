output "messaging" {
  description = "Configuração de integração. Não contém credenciais."
  value = {
    prefix      = local.prefix
    environment = var.environment
    accountId   = var.account_id
    region      = var.region
    topics      = { for event, t in aws_sns_topic.event : event => t.arn }
    queues = { for key, event in local.routes : key => {
      event  = event
      name   = aws_sqs_queue.consumer[key].name
      arn    = aws_sqs_queue.consumer[key].arn
      url    = aws_sqs_queue.consumer[key].url
      dlqUrl = aws_sqs_queue.dead[key].url
      dlqArn = aws_sqs_queue.dead[key].arn
    } }
    probeEnabled = var.enable_probe
    probeQueue   = local.probe_queue
    logGroup     = try(aws_cloudwatch_log_group.probe[0].name, null)
  }
}

output "policies" {
  description = "Políticas para auditoria e simulação mesmo quando a conta não permite criar IAM."
  value       = local.policies
}

output "budget_name" {
  value = try(aws_budgets_budget.monthly[0].name, null)
}
