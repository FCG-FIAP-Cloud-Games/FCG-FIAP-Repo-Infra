variable "account_id" {
  description = "Conta AWS autorizada para este ambiente."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Informe o ID AWS de 12 dígitos."
  }
}

variable "region" {
  description = "Região AWS onde está o EKS."
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Nome curto do ambiente."
  type        = string
  default     = "lab"
  validation {
    condition     = contains(["lab", "shared"], var.environment)
    error_message = "Use lab para validação ou shared para integração."
  }
}

variable "eks_cluster_name" {
  description = "Nome do cluster EKS existente. O ambiente padrão do EP01 cria fcg-eks-lab."
  type        = string
  default     = "fcg-eks-lab"
}

variable "eks_node_group_name" {
  description = "Nome do managed node group que executa o backend de prova."
  type        = string
  default     = "apis"
}

variable "allowed_origins" {
  description = "Origens CORS explícitas permitidas pelo gateway."
  type        = list(string)
  default     = ["http://localhost:3000"]
}

variable "route_keys" {
  description = "Rotas HTTP API associadas ao backend privado."
  type        = set(string)
  default     = ["ANY /health", "ANY /"]
}

variable "authorizer_id" {
  description = "ID opcional do Authorizer HTTP API criado por outro card."
  type        = string
  default     = null
  nullable    = true
}

variable "authorization_type" {
  description = "NONE para a prova, JWT ou CUSTOM para integração com um Authorizer."
  type        = string
  default     = "NONE"
  validation {
    condition     = contains(["NONE", "JWT", "CUSTOM"], var.authorization_type)
    error_message = "Use NONE, JWT ou CUSTOM."
  }
  validation {
    condition     = (var.authorization_type == "NONE" && var.authorizer_id == null) || (var.authorization_type != "NONE" && var.authorizer_id != null)
    error_message = "Informe authorizer_id para JWT/CUSTOM e deixe-o nulo para NONE."
  }
}
