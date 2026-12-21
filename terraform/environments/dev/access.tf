variable "manage_iam" {
  type        = bool
  default     = false
  description = "Criar políticas e, se necessário, a role da função de prova."
}

variable "runtime_roles" {
  type        = map(string)
  default     = {}
  description = "Nomes de roles de execução preexistentes por componente. Nunca use a role de provisionamento."
  validation {
    condition = (length(var.runtime_roles) == 0 || var.manage_iam) && length(distinct(values(var.runtime_roles))) == length(var.runtime_roles) && alltrue([
      for actor, role in var.runtime_roles : contains(["users", "catalog", "payments", "notifications", "test"], actor) &&
      (actor != "test" || var.environment == "lab") && can(regex("^[A-Za-z0-9+=,.@_-]{1,64}$", role))
    ])
    error_message = "Informe roles distintas, válidas e exclusivas dos serviços, com manage_iam ativo. O cliente de teste só existe em lab."
  }
}

locals {
  consume = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:ChangeMessageVisibility", "sqs:GetQueueAttributes"]
  publish = { users = "UserCreatedEvent", catalog = "OrderPlacedEvent", payments = "PaymentProcessedEvent" }
  consume_routes = {
    users         = []
    catalog       = ["catalog-payment-processed"]
    payments      = ["payments-order-placed"]
    notifications = ["notifications-user-created", local.probe_queue]
  }
  policies = merge({
    for component, keys in local.consume_routes : component => jsonencode({
      Version = "2012-10-17"
      Statement = concat(
        component == "notifications" ? [] : [{
          Effect   = "Allow"
          Action   = ["sns:Publish"]
          Resource = [aws_sns_topic.event[local.publish[component]].arn]
        }],
        length(keys) == 0 ? [] : [{
          Effect   = "Allow"
          Action   = local.consume
          Resource = [for key in keys : aws_sqs_queue.consumer[key].arn]
        }]
      )
    })
    }, local.lab ? {
    test = jsonencode({
      Version = "2012-10-17"
      Statement = [
        { Effect = "Allow", Action = ["sns:Publish"], Resource = [for t in aws_sns_topic.event : t.arn] },
        { Effect = "Allow", Action = concat(local.consume, ["sqs:SendMessage"]), Resource = [for q in aws_sqs_queue.consumer : q.arn] },
        { Effect = "Allow", Action = local.consume, Resource = [for q in aws_sqs_queue.dead : q.arn] }
      ]
    })
  } : {})
}

resource "aws_iam_policy" "runtime" {
  for_each = var.manage_iam ? toset(keys(local.policies)) : toset([])
  name     = "${local.prefix}-${each.key}"
  policy   = local.policies[each.key]
}

resource "aws_iam_role_policy_attachment" "runtime" {
  for_each   = var.runtime_roles
  role       = each.value
  policy_arn = aws_iam_policy.runtime[each.key].arn
}
