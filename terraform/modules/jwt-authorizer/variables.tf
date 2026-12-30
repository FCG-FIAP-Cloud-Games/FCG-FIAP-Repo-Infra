variable "api_id" {
  type        = string
  nullable    = false
  description = "ID da HTTP API existente."
  validation {
    condition     = can(regex("^[a-z0-9]+$", var.api_id))
    error_message = "Informe o ID da HTTP API."
  }
}

variable "api_execution_arn" {
  type        = string
  nullable    = false
  description = "Execution ARN da mesma HTTP API, sem estágio."
  validation {
    condition     = can(regex("^arn:aws:execute-api:[a-z0-9-]+:[0-9]{12}:[a-z0-9]+$", var.api_execution_arn)) && endswith(var.api_execution_arn, ":${var.api_id}")
    error_message = "O execution ARN precisa identificar a API informada."
  }
}

variable "function_name" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]{1,64}$", var.function_name))
    error_message = "Nome de função inválido."
  }
}

variable "lambda_package_path" {
  type        = string
  nullable    = false
  description = "ZIP gerado pelo script de empacotamento, relativo ao root ou absoluto."
  validation {
    condition     = endswith(var.lambda_package_path, ".zip") && can(filebase64sha256(var.lambda_package_path))
    error_message = "Gere o ZIP antes do plano."
  }
}

variable "execution_role_arn" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^arn:aws:iam::[0-9]{12}:role/([A-Za-z0-9+=,.@_-]+/)*[A-Za-z0-9+=,.@_-]+$", var.execution_role_arn)) && try(split(":", var.execution_role_arn)[4] == split(":", var.api_execution_arn)[4], false)
    error_message = "Forneça uma role existente na conta da API."
  }
}

variable "manage_role_policy" {
  description = "Anexar política inline à role dedicada. Por padrão o administrador gerencia a política."
  type        = bool
  nullable    = false
  default     = false
}

variable "jwks_bucket_mode" {
  type        = string
  nullable    = false
  description = "create cria um bucket dedicado. reuse delega todos os controles ao proprietário."
  validation {
    condition     = contains(["create", "reuse"], var.jwks_bucket_mode)
    error_message = "Escolha explicitamente create ou reuse."
  }
}

variable "jwks_bucket_name" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.jwks_bucket_name)) && !can(regex("(^xn--|^sthree-|^amzn-s3-demo-|-s3alias$|--ol-s3$|--x-s3$|--table-s3$)", var.jwks_bucket_name))
    error_message = "Escolha um nome de bucket S3 regional sem pontos ou prefixos e sufixos reservados."
  }
}

variable "jwks_object_key" {
  type     = string
  default  = "jwks/current.json"
  nullable = false
  validation {
    condition     = length(var.jwks_object_key) <= 1024 && alltrue([for part in split("/", var.jwks_object_key) : can(regex("^[A-Za-z0-9._-]+$", part)) && !contains([".", ".."], part)])
    error_message = "Informe um caminho JWKS sem curingas ou segmentos relativos."
  }
}

variable "log_retention_days" {
  type     = number
  default  = 14
  nullable = false
  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "Escolha um período de retenção finito suportado pelo CloudWatch."
  }
}

variable "jwks_settings" {
  type = object({
    refresh_seconds   = optional(number, 60)
    max_age_seconds   = optional(number, 900)
    min_retry_seconds = optional(number, 5)
    timeout_ms        = optional(number, 2000)
    max_bytes         = optional(number, 65536)
    max_keys          = optional(number, 10)
  })
  default  = {}
  nullable = false
  validation {
    condition = (alltrue([for v in values(var.jwks_settings) : v >= 1 && v == floor(v) && v <= 2147483647]) &&
      var.jwks_settings.min_retry_seconds <= var.jwks_settings.refresh_seconds &&
      var.jwks_settings.refresh_seconds < var.jwks_settings.max_age_seconds &&
    var.jwks_settings.timeout_ms < 5000 && var.jwks_settings.max_bytes <= 65536 && var.jwks_settings.max_keys <= 10)
    error_message = "Respeite os intervalos do cache, o timeout da função e os limites de 64 KiB e 10 chaves."
  }
}
