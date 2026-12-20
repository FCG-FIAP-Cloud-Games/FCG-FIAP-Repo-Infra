variable "account_id" {
  description = "Conta de destino confirmada pelo responsável."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Use os 12 dígitos da conta de destino."
  }
}

variable "region" {
  type    = string
  default = "us-east-1"
  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]+$", var.region))
    error_message = "Região inválida."
  }
}

variable "owner" {
  description = "Identificador curto do laboratório ou equipe, sem e-mail."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,14}$", var.owner))
    error_message = "Use de 2 a 15 caracteres minúsculos, dígitos ou hífens."
  }
}

variable "environment" {
  type    = string
  default = "lab"
  validation {
    condition     = contains(["lab", "shared"], var.environment)
    error_message = "Use lab para testes ou shared para integração."
  }
}
