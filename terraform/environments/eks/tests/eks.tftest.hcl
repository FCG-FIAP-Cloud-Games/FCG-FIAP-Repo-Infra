mock_provider "aws" {
  mock_data "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/Example" }
  }
  mock_data "aws_subnets" {
    defaults = { ids = ["subnet-a", "subnet-b", "subnet-c"] }
  }
  mock_data "aws_subnet" {
    defaults = {
      availability_zone_id       = "use1-az1"
      map_public_ip_on_launch    = true
      available_ip_address_count = 64
    }
  }
}

variables {
  account_id  = "123456789012"
  operator_ip = "192.0.2.1"
}

run "lab" {
  command = plan
  override_data {
    target = data.aws_subnet.lab["subnet-c"]
    values = { availability_zone_id = "use1-az3" }
  }
  assert {
    condition     = aws_eks_cluster.lab.vpc_config[0].subnet_ids == toset(["subnet-a", "subnet-b"]) && aws_eks_cluster.lab.vpc_config[0].endpoint_private_access && one(aws_eks_cluster.lab.vpc_config[0].public_access_cidrs) == "192.0.2.1/32"
    error_message = "O EKS deve ignorar a zona incompatível e restringir a administração pública ao operador."
  }
  assert {
    condition     = aws_eks_node_group.lab.scaling_config[0].max_size == 1 && aws_launch_template.lab.metadata_options[0].http_put_response_hop_limit == 1
    error_message = "O laboratório deve limitar o grupo a um nó e restringir o acesso dos pods ao IMDS."
  }
}

run "sem_rede" {
  command = plan
  override_data {
    target = data.aws_subnets.default
    values = { ids = ["subnet-a"] }
  }
  expect_failures = [aws_eks_cluster.lab]
}

run "intervalo_publico" {
  command = plan
  variables {
    operator_ip = "0.0.0.0/0"
  }
  expect_failures = [var.operator_ip]
}
