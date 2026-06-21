output "load_balancer_dns" {
  value       = aws_lb.alb.dns_name
  description = "Acesse este endereço no seu navegador para ver o frontend da aplicação"
}

output "dynamodb_table_name" {
  value       = aws_dynamodb_table.pokemons.name
  description = "Nome da tabela criada no DynamoDB"
}