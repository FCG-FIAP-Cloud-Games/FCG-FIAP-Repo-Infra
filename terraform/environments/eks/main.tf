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
  region              = "us-east-1"
  allowed_account_ids = [var.account_id]
  default_tags {
    tags = { Project = "FCG", Environment = "eks-lab", ManagedBy = "Terraform" }
  }
}

variable "account_id" {
  description = "Conta do Learner Lab, conferida antes de qualquer alteração."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Informe os 12 dígitos da conta do laboratório."
  }
}

variable "operator_ip" {
  description = "IPv4 público do operador, sem a máscara."
  type        = string
  validation {
    condition     = can(cidrnetmask("${var.operator_ip}/32")) && var.operator_ip != "0.0.0.0"
    error_message = "Informe um IPv4, sem barra ou intervalo."
  }
}

variable "cluster_role" {
  type    = string
  default = "LabEksClusterRole"
}

variable "node_role" {
  type    = string
  default = "LabEksNodeRole"
}

data "aws_iam_role" "cluster" {
  name = var.cluster_role
}

data "aws_iam_role" "node" {
  name = var.node_role
}

# Somente sub-redes padrão. O EKS não aceita use1-az3 para o plano de controle.
data "aws_subnets" "default" {
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

data "aws_subnet" "lab" {
  for_each = toset(data.aws_subnets.default.ids)
  id       = each.key
}

locals {
  name = "fcg-eks-lab"
  subnets = sort([for id, subnet in data.aws_subnet.lab : id
    if subnet.availability_zone_id != "use1-az3" && subnet.map_public_ip_on_launch && subnet.available_ip_address_count >= 16
  ])
}

resource "aws_eks_cluster" "lab" {
  name     = local.name
  role_arn = data.aws_iam_role.cluster.arn

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  upgrade_policy {
    support_type = "STANDARD"
  }

  vpc_config {
    subnet_ids              = local.subnets
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = ["${var.operator_ip}/32"]
  }

  lifecycle {
    precondition {
      condition     = length(local.subnets) >= 2
      error_message = "O laboratório precisa de duas sub-redes padrão com IPv4 público em zonas compatíveis."
    }
  }
}

# O disco do nó dura apenas durante a demonstração. O IMDS não fica disponível aos pods das APIs.
resource "aws_launch_template" "lab" {
  name_prefix = "${local.name}-"

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_type           = "gp3"
      volume_size           = 20
      encrypted             = "true"
      delete_on_termination = "true"
    }
  }

  user_data = base64encode(<<-MIME
    MIME-Version: 1.0
    Content-Type: multipart/mixed; boundary="FCG"

    --FCG
    Content-Type: text/x-shellscript; charset="us-ascii"

    #!/bin/bash
    set -eu
    install -d -m 0700 -o 1654 -g 1654 /var/lib/fcg/users
    install -d -m 0700 /var/lib/fcg/postgres
    --FCG--
  MIME
  )
}

resource "aws_eks_node_group" "lab" {
  cluster_name    = aws_eks_cluster.lab.name
  node_group_name = "apis"
  node_role_arn   = data.aws_iam_role.node.arn
  subnet_ids      = local.subnets
  instance_types  = ["t3.large"]
  ami_type        = "AL2023_x86_64_STANDARD"

  launch_template {
    id      = aws_launch_template.lab.id
    version = aws_launch_template.lab.latest_version
  }

  scaling_config {
    desired_size = 1
    min_size     = 1
    max_size     = 1
  }
}

output "cluster_arn" {
  value = aws_eks_cluster.lab.arn
}
