mock_provider "aws" {
  mock_data "aws_eks_cluster" {
    defaults = {
      vpc_config = [{
        vpc_id                    = "vpc-0123456789abcdef0"
        subnet_ids                = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
        cluster_security_group_id = "sg-0123456789abcdef0"
      }]
    }
  }

  mock_data "aws_eks_node_group" {
    defaults = {
      resources = [{
        autoscaling_groups = [{ name = "fcg-eks-lab-apis-12345678" }]
      }]
    }
  }
}

variables {
  account_id = "123456789012"
}

run "private_gateway_probe" {
  command = plan

  assert {
    condition     = aws_lb.probe.internal && aws_lb.probe.load_balancer_type == "network"
    error_message = "O backend de prova deve ficar atrás de um NLB interno."
  }

  assert {
    condition     = aws_lb_target_group.probe.target_type == "instance" && aws_lb_target_group.probe.port == 32080
    error_message = "O NLB deve encaminhar somente ao NodePort 32080 dos nós EKS."
  }

  assert {
    condition     = aws_autoscaling_attachment.probe.autoscaling_group_name == "fcg-eks-lab-apis-12345678"
    error_message = "O target group deve acompanhar o ASG do managed node group."
  }

  assert {
    condition     = module.gateway.api_protocol_type == "HTTP" && module.gateway.stage_name == "$default"
    error_message = "A prova deve publicar HTTP API v2 no estágio de deployment automático."
  }
}

run "routes_accept_external_authorizer" {
  command = plan
  variables {
    route_keys         = ["ANY /health", "ANY /games/{proxy+}"]
    authorizer_id      = "auth-test123"
    authorization_type = "JWT"
  }

  assert {
    condition     = length(module.gateway.route_authorization_types) == 2 && alltrue([for auth_type in values(module.gateway.route_authorization_types) : auth_type == "JWT"])
    error_message = "Rotas configuráveis devem aceitar authorizer JWT externo."
  }
}
