terraform {
  required_version = ">= 1.11.0, < 2.0.0"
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
    }
  }
}

locals {
  name = "fcg-${var.environment}-gateway-probe"
}
