mock_provider "aws" {}

variables {
  region         = "us-east-1"
  account_id     = "123456789012"
  owner          = "local"
  environment    = "lab"
  enable_probe   = false
  probe_role_arn = null
  manage_iam     = false
  runtime_roles  = {}
  budget         = null
}

run "messaging" {
  command = plan
  assert {
    condition     = length(aws_sns_topic.event) == 3 && length(aws_sqs_queue.consumer) == 4 && length(aws_sqs_queue.dead) == 4
    error_message = "Esperados três tópicos, quatro filas e quatro DLQs."
  }
  assert {
    condition     = length(aws_sns_topic_subscription.route) == 4 && alltrue([for sub in aws_sns_topic_subscription.route : sub.raw_message_delivery])
    error_message = "Todos os consumidores recebem JSON direto."
  }
  assert {
    condition     = sort([for key, event in local.routes : key if event == "PaymentProcessedEvent"]) == sort(["notifications-payment-processed", "catalog-payment-processed"])
    error_message = "O pagamento precisa chegar aos dois consumidores."
  }
  assert {
    condition     = length(aws_iam_policy.runtime) == 0 && length(aws_budgets_budget.monthly) == 0 && length(aws_lambda_function.probe) == 0
    error_message = "A primeira etapa deve funcionar sem IAM, Budgets e Lambda."
  }
}

run "full_lab" {
  command = plan
  variables {
    manage_iam   = true
    enable_probe = true
    budget       = { usd = 5, emails = ["demo@example.invalid"] }
  }
  assert {
    condition     = length(aws_iam_policy.runtime) == 5 && length(aws_iam_role.probe) == 1 && length(aws_lambda_event_source_mapping.probe) == 1
    error_message = "Faltam políticas ou o gatilho da prova."
  }
  assert {
    condition     = aws_sqs_queue.consumer[local.probe_queue].visibility_timeout_seconds >= 6 * aws_lambda_function.probe[0].timeout && length(aws_budgets_budget.monthly[0].notification) == 2
    error_message = "Confira visibilidade e alertas."
  }
}

run "academy" {
  command = plan
  variables {
    enable_probe   = true
    probe_role_arn = "arn:aws:iam::123456789012:role/LabRole"
  }
  assert {
    condition     = length(aws_iam_role.probe) == 0 && length(aws_lambda_function.probe) == 1
    error_message = "Não deve criar outra role para uma role fornecida."
  }
}

run "reject_role_from_another_account" {
  command = plan
  variables {
    probe_role_arn = "arn:aws:iam::000000000000:role/LabRole"
  }
  expect_failures = [var.probe_role_arn]
}


run "reject_shared_workload_in_lab_workspace" {
  command = plan
  variables {
    environment = "shared"
  }
  expect_failures = [terraform_data.scope]
}

run "reject_reused_role" {
  command = plan
  variables {
    manage_iam    = true
    runtime_roles = { users = "SameRole", catalog = "SameRole" }
  }
  expect_failures = [var.runtime_roles]
}

run "check_consumption_and_redrive" {
  command = plan
  assert {
    condition = alltrue([for key, q in aws_sqs_queue.consumer :
      q.receive_wait_time_seconds == 10 && q.sqs_managed_sse_enabled &&
      q.message_retention_seconds < aws_sqs_queue.dead[key].message_retention_seconds &&
      aws_sqs_queue.dead[key].sqs_managed_sse_enabled
    ])
    error_message = "Confira criptografia, espera longa e retenção das filas."
  }
  assert {
    condition     = length(aws_sqs_queue_redrive_policy.consumer) == 4 && length(aws_sqs_queue_policy.delivery) == 4 && length(aws_sqs_queue_redrive_allow_policy.dead) == 4
    error_message = "Falta uma política de entrega ou de isolamento das DLQs."
  }
}
