locals {
  events = {
    UserCreatedEvent      = "user-created"
    OrderPlacedEvent      = "order-placed"
    PaymentProcessedEvent = "payment-processed"
  }

  # Uma fila por consumidor. Catálogo e notificações precisam do mesmo pagamento.
  routes = {
    "notifications-user-created"      = "UserCreatedEvent"
    "payments-order-placed"           = "OrderPlacedEvent"
    "catalog-payment-processed"       = "PaymentProcessedEvent"
    "notifications-payment-processed" = "PaymentProcessedEvent"
  }
  probe_queue = "notifications-payment-processed"
}

resource "aws_sns_topic" "event" {
  for_each   = local.events
  name       = "${local.prefix}-${each.value}"
  depends_on = [terraform_data.scope]
}

resource "aws_sqs_queue" "dead" {
  for_each                  = local.routes
  name                      = "${local.prefix}-${each.key}-dlq"
  message_retention_seconds = 1209600
  sqs_managed_sse_enabled   = true
  depends_on                = [terraform_data.scope]
}

resource "aws_sqs_queue" "consumer" {
  for_each                   = local.routes
  name                       = "${local.prefix}-${each.key}"
  visibility_timeout_seconds = 30
  message_retention_seconds  = 345600
  receive_wait_time_seconds  = 10
  sqs_managed_sse_enabled    = true
  depends_on                 = [terraform_data.scope]

  # A política é gerenciada e verificada pelo recurso dedicado abaixo.
  # A fila também lê o JSON, que pode vir com outra formatação.
  lifecycle {
    ignore_changes = [redrive_policy]
  }
}

resource "aws_sqs_queue_redrive_policy" "consumer" {
  for_each  = local.routes
  queue_url = aws_sqs_queue.consumer[each.key].url
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dead[each.key].arn
    maxReceiveCount     = 5
  })
}

resource "aws_sqs_queue_redrive_allow_policy" "dead" {
  for_each  = local.routes
  queue_url = aws_sqs_queue.dead[each.key].url
  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.consumer[each.key].arn]
  })
}

resource "aws_sqs_queue_policy" "delivery" {
  # As duas políticas escrevem atributos na mesma fila. Aguarde a DLQ antes de liberar a entrega.
  depends_on = [aws_sqs_queue_redrive_policy.consumer]
  for_each   = local.routes
  queue_url  = aws_sqs_queue.consumer[each.key].url
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "FromAuthorizedTopic"
      Effect    = "Allow"
      Principal = { Service = "sns.amazonaws.com" }
      Action    = "sqs:SendMessage"
      Resource  = aws_sqs_queue.consumer[each.key].arn
      Condition = { ArnEquals = { "aws:SourceArn" = aws_sns_topic.event[each.value].arn } }
    }]
  })
}

resource "aws_sns_topic_subscription" "route" {
  for_each             = local.routes
  protocol             = "sqs"
  endpoint             = aws_sqs_queue.consumer[each.key].arn
  topic_arn            = aws_sns_topic.event[each.value].arn
  raw_message_delivery = true
  depends_on           = [aws_sqs_queue_policy.delivery]
}
