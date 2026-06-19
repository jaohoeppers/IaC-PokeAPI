output "load_balancer_dns" {
  value       = aws_lb.alb.dns_name
  description = "Acesse este endereço no seu navegador para ver o frontend da aplicação"
}

output "database_endpoint" {
  value       = aws_db_instance.postgres.endpoint
  description = "Endereço do banco de dados (Host:Port) para conexão"
}