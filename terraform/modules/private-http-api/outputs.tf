output "api_id" {
  description = "ID do HTTP API."
  value       = aws_apigatewayv2_api.this.id
}

output "invoke_url" {
  description = "URL HTTPS pública gerenciada pelo API Gateway."
  value       = aws_apigatewayv2_stage.default.invoke_url
}

output "vpc_link_id" {
  description = "ID do VPC Link privado."
  value       = aws_apigatewayv2_vpc_link.this.id
}

output "api_protocol_type" {
  description = "Protocolo do API Gateway."
  value       = aws_apigatewayv2_api.this.protocol_type
}

output "stage_name" {
  description = "Estágio de deployment configurado."
  value       = aws_apigatewayv2_stage.default.name
}

output "route_authorization_types" {
  description = "Tipo de autorização configurado por chave de rota."
  value       = { for key, route in aws_apigatewayv2_route.this : key => route.authorization_type }
}
