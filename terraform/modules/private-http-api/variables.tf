variable "name" {
  description = "Prefixo curto usado nos recursos do API Gateway."
  type        = string
}

variable "vpc_link_subnet_ids" {
  description = "Subnets do EKS/VPC em pelo menos duas zonas de disponibilidade."
  type        = list(string)
  validation {
    condition     = length(var.vpc_link_subnet_ids) >= 2
    error_message = "O VPC Link precisa de subnets em pelo menos duas zonas."
  }
}

variable "backend_listener_arn" {
  description = "ARN do listener HTTP do NLB interno privado."
  type        = string
}

variable "vpc_link_security_group_id" {
  description = "Security group dedicado, sem ingress, para as ENIs do VPC Link."
  type        = string
}

variable "route_keys" {
  description = "Rotas HTTP API associadas à integração privada. Ex.: ANY /probe/{proxy+}."
  type        = set(string)
  default     = ["ANY /health", "ANY /"]
}

variable "allowed_origins" {
  description = "Origens CORS permitidas. Use origens explícitas nos ambientes compartilhados."
  type        = list(string)
  default     = ["http://localhost:3000"]
}

variable "cors_allow_methods" {
  description = "Métodos permitidos no preflight CORS."
  type        = list(string)
  default     = ["GET", "OPTIONS"]
}

variable "cors_allow_headers" {
  description = "Headers permitidos no preflight CORS."
  type        = list(string)
  default     = ["content-type", "authorization", "x-request-id"]
}

variable "throttling_burst_limit" {
  description = "Limite de rajada por estágio do HTTP API."
  type        = number
  default     = 50
}

variable "throttling_rate_limit" {
  description = "Limite médio de requisições por segundo por estágio do HTTP API."
  type        = number
  default     = 25
}

variable "log_retention_days" {
  description = "Retenção dos logs de acesso do API Gateway."
  type        = number
  default     = 7
}

variable "authorizer_id" {
  description = "ID opcional de um authorizer HTTP API criado por outro módulo."
  type        = string
  default     = null
  nullable    = true
}

variable "authorization_type" {
  description = "NONE, JWT ou CUSTOM; quando não for NONE, authorizer_id é obrigatório."
  type        = string
  default     = "NONE"
  validation {
    condition     = contains(["NONE", "JWT", "CUSTOM"], var.authorization_type)
    error_message = "Use NONE, JWT ou CUSTOM."
  }
  validation {
    condition     = (var.authorization_type == "NONE" && var.authorizer_id == null) || (var.authorization_type != "NONE" && var.authorizer_id != null)
    error_message = "Informe um authorizer_id para JWT/CUSTOM e deixe-o nulo para NONE."
  }
}
