variable "api_id" {
  description = "ID da HTTP API compartilhada do EP03-01."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.api_id) != ""
    error_message = "Informe o ID da HTTP API."
  }
}

variable "vpc_link_id" {
  description = "ID do VPC Link da HTTP API."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.vpc_link_id) != ""
    error_message = "Informe o ID do VPC Link."
  }
}

variable "listener_arn" {
  description = "ARN do listener HTTP do balanceador interno que encaminha as rotas de Users."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^arn:[^:]+:elasticloadbalancing:[^:]+:[0-9]{12}:listener/(app|net)/[^/]+/[^/]+/[^/]+$", var.listener_arn))
    error_message = "Use o ARN de um listener de ALB ou NLB, não a URL do serviço Kubernetes."
  }
}

variable "authorizer_id" {
  description = "ID do autorizador do EP03-04 na mesma HTTP API."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.authorizer_id) != ""
    error_message = "As rotas protegidas exigem um autorizador."
  }
}

variable "authorizer_type" {
  description = "JWT para o autorizador nativo ou CUSTOM para o Lambda Authorizer."
  type        = string
  nullable    = false

  validation {
    condition     = contains(["JWT", "CUSTOM"], var.authorizer_type)
    error_message = "Escolha JWT ou CUSTOM. Não é permitido desativar a autorização."
  }
}
