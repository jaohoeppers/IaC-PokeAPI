variable "aws_region" {
  type        = string
  default     = "us-east-1"
  description = "Regiao da AWS para deploy da infraestrutura"
}

variable "db_name" {
  type        = string
  default     = "pokemon_db"
  description = "Nome da tabela ou banco de dados de persistencia"
}

variable "lab_access_key" {
  type        = string
  default     = ""
  sensitive   = true
  description = "Access Key ID temporaria do laboratorio (deixe vazio para conta pessoal)"
}

variable "lab_secret_key" {
  type        = string
  default     = ""
  sensitive   = true
  description = "Secret Access Key temporaria do laboratorio (deixe vazio para conta pessoal)"
}

variable "lab_session_token" {
  type        = string
  default     = ""
  sensitive   = true
  description = "Session Token temporario do laboratorio (deixe vazio para conta pessoal)"
}