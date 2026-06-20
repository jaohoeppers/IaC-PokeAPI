variable "aws_region" {
  type        = string
  default     = "us-east-1"
  description = "Região da AWS para deploy da infraestrutura"
}

variable "db_name" {
  type        = string
  default     = "pokemon_db"
  description = "Nome do banco de dados PostgreSQL"
}

variable "db_user" {
  type        = string
  default     = "postgres_user"
  description = "Usuário master do banco de dados"
}

variable "db_password" {
  type        = string
  default     = "SenhaSuperSegura123!"
  sensitive   = true
  description = "Senha master do banco de dados"
}

variable "lab_access_key" {
  type        = string
  sensitive   = true
  description = "Access Key ID temporária fornecida pelo laboratório da AWS"
}

variable "lab_secret_key" {
  type        = string
  sensitive   = true
  description = "Secret Access Key temporária fornecida pelo laboratório da AWS"
}

variable "lab_session_token" {
  type        = string
  sensitive   = true
  description = "Session Token temporário fornecido pelo laboratório da AWS"
}