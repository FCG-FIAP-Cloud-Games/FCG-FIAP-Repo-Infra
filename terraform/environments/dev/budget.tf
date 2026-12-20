variable "budget" {
  description = "Teto de referência em USD para o custo mensal da conta inteira. null desliga o recurso."
  type = object({
    usd    = number
    emails = set(string)
  })
  default = null
  validation {
    condition = var.budget == null ? true : (var.budget.usd > 0 && length(var.budget.emails) >= 1 && length(var.budget.emails) <= 10 && alltrue([
      for email in var.budget.emails : can(regex("^[^ @]+@[^ @]+[.][^ @]+$", email))
    ]))
    error_message = "Informe um valor positivo e de 1 a 10 destinatários."
  }
}

resource "aws_budgets_budget" "monthly" {
  count        = var.budget == null ? 0 : 1
  name         = "${local.prefix}-monthly"
  budget_type  = "COST"
  time_unit    = "MONTHLY"
  limit_amount = tostring(var.budget.usd)
  limit_unit   = "USD"
  cost_types {
    include_credit = false
    include_refund = false
  }
  dynamic "notification" {
    for_each = { ACTUAL = 80, FORECASTED = 100 }
    content {
      comparison_operator        = "GREATER_THAN"
      notification_type          = notification.key
      threshold                  = notification.value
      threshold_type             = "PERCENTAGE"
      subscriber_email_addresses = var.budget.emails
    }
  }
  depends_on = [terraform_data.scope]
}
