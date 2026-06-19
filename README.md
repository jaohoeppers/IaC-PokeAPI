# IaC PokeAPI com Terraform

Este projeto provisiona uma infraestrutura completa e escalável na AWS para um sistema basico de captura e processamento de dados.

---

## 1. Como Funciona a Arquitetura

1. **Frontend (React):** Consome a PokeAPI pública e envia eventos de salvamento diretamente em uma fila **Amazon SQS**. O frontend roda em um cluster Kubernetes (K3s), onde o nó Master é uma EC2 pública e os nós Workers são gerenciados por um Auto Scaling Group (ASG) privado por trás de um Application Load Balancer (ALB).
2. **Processamento (Lambda):** Uma função **AWS Lambda** é disparada pelo gatilho do SQS, consome as mensagens da fila e realiza a persistência dos dados.
3. **Armazenamento (RDS):** Os dados são consolidados em um banco de dados **Amazon RDS PostgreSQL** configurado com acesso público para permitir conexões e análises externas de forma direta.

### Recursos de Infraestrutura Criados:
* **Rede:** 1 VPC, 2 Subnets Públicas (com Internet Gateway) e 2 Subnets Privadas (com NAT Gateway).
* **Computação:** 1 EC2 Master (pública), ASG com EC2 Workers (privadas) e 1 RDS PostgreSQL (público).
* **Integração:** 1 ALB público, 1 Fila SQS Standard e 1 Função AWS Lambda com gatilho SQS configurado.

---

## 2. Pré-requisitos Locais

1. Instale o **AWS CLI** e o **Terraform** na sua máquina.
2. Crie um usuário no IAM da AWS com a política `AdministratorAccess`, gere uma **Access Key** e configure suas credenciais locais executando:
   ```bash
   aws configure
   ```

---

## 3. Como Implantar a Infraestrutura

Navegue até a pasta `infra` do projeto pelo terminal e execute os seguintes comandos:

```bash
# 1. Inicializar o diretório e baixar os provedores da AWS
terraform init

# 2. Gerar o plano de execução de infraestrutura
terraform plan -out tfplan

# 3. Aplicar as alterações para construir os recursos na nuvem
terraform apply tfplan
```

O processo leva de 5 a 10 minutos para concluir. Ao final, o terminal exibirá as variáveis de saída (`outputs`) com o DNS do Load Balancer e o Endpoint de conexão do RDS.

---

## 4. Inicialização do Banco de Dados

Como o banco RDS PostgreSQL foi configurado no Terraform para permitir conexões externas, você pode criar as tabelas necessárias diretamente do seu computador local:

1. Abra um cliente PostgreSQL de sua preferência (como DBeaver, pgAdmin ou o próprio terminal).
2. Conecte-se ao banco usando as seguintes credenciais:
   * **Host:** O endereço `database_endpoint` exibido no terminal após o término do deploy do Terraform.
   * **Porta:** `5432`
   * **Database:** `pokemon_db`
   * **Username:** `postgres_user`
   * **Password:** `senha_em_main.tf`
3. Com a conexão estabelecida, execute o conteúdo do script SQL (`data/schema.sql`) para criar a tabela de Pokémons e preparar o ambiente para receber os dados enviados pelo frontend.