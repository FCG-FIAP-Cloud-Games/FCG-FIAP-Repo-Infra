output "gateway_url" {
  description = "Endpoint HTTPS do API Gateway para validar o backend de teste."
  value       = module.gateway.invoke_url
}

output "gateway_id" {
  value = module.gateway.api_id
}

output "vpc_link_id" {
  value = module.gateway.vpc_link_id
}

output "vpc_link_security_group_id" {
  value = aws_security_group.vpc_link.id
}

output "internal_nlb_dns_name" {
  description = "DNS interno do NLB de prova, resolvível somente na VPC."
  value       = aws_lb.probe.dns_name
}

output "eks_node_group_autoscaling_group" {
  description = "Auto Scaling Group registrado no target group do NLB."
  value       = local.node_group_asg_name
}
