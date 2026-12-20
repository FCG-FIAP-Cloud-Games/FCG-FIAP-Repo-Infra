terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75.0"
    }
  }
}

provider "aws" {
  region              = var.region
  allowed_account_ids = [var.account_id]
  default_tags {
    tags = {
      Project     = "FCG"
      ManagedBy   = "Terraform"
      Environment = var.environment
      Owner       = var.owner
    }
  }
}

locals {
  prefix = "fcg-${var.environment}-${var.owner}"
  lab    = var.environment == "lab"
}

resource "terraform_data" "scope" {
  input = local.prefix
  lifecycle {
    precondition {
      condition     = terraform.workspace == local.prefix
      error_message = "Escolha o workspace ${local.prefix} antes de planejar ou aplicar."
    }
  }
}
