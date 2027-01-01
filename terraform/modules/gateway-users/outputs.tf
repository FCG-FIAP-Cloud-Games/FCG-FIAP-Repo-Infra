output "integration_id" {
  description = "Integração privada da UsersAPI na HTTP API."
  value       = aws_apigatewayv2_integration.users.id
}

output "routes" {
  description = "Rotas da UsersAPI e tipo de autorização para conferência no ambiente compartilhado."
  value       = { for key, route in aws_apigatewayv2_route.users : key => route.authorization_type }
}
