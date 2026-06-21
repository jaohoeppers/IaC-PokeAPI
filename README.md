# IaC PokeAPI com Terraform (Híbrido - Pessoal / Lab AWS)

Este projeto provisiona uma infraestrutura completa, resiliente e híbrida na AWS para um sistema básico de captura e processamento de dados de Pokémons. O modelo foi desenhado para se adaptar automaticamente tanto a uma **Conta Pessoal** quanto a ambientes de **Laboratório AWS (como AWS Academy)**.

---

## 1. Como Funciona a Arquitetura

1. **Frontend (React):** Consome a PokeAPI pública e publica eventos de salvamento diretamente em uma fila **Amazon SQS**. O frontend roda em um cluster Kubernetes (K3s), onde o nó Master é uma EC2 pública e os nós Workers são gerenciados por um Auto Scaling Group (ASG) privado por trás de um Application Load Balancer (ALB).
2. **Processamento (Lambda):** Uma função **AWS Lambda** é disparada pelo gatilho do SQS, consome as mensagens da fila e realiza a persistência dos dados de forma transparente utilizando a SDK nativa da AWS (`boto3`).
3. **Armazenamento (DynamoDB):** Os dados são consolidados em uma tabela do **Amazon DynamoDB**. Sendo um banco de dados NoSQL totalmente gerenciado, os dados são distribuídos e replicados automaticamente em Multi-AZ (múltiplas zonas de disponibilidade) de forma nativa pela AWS, garantindo alta resiliência sem necessidade de gerenciamento de servidores.

### Lógica Híbrida de Implantação:
O código Terraform analisa a presença das chaves de sessão do laboratório para alternar o modo de deploy:
* **Modo Laboratório AWS (`is_lab = true`):** Ignora a criação de recursos de identidade e permissões IAM (evitando bloqueios de políticas restritivas do ambiente) e reaproveita os perfis pré-configurados do próprio laboratório (`LabRole` e `LabInstanceProfile`).
* **Modo Conta Pessoal (`is_lab = false`):** Cria do zero todo o ecossistema de segurança de forma isolada, incluindo perfis de instância das máquinas EC2, chaves de acesso exclusivas do frontend e as roles de execução do Lambda.

---

## 2. Pré-requisitos Locais

Instale o **AWS CLI** e o **Terraform** na sua máquina local antes de prosseguir.

### Cenário A: Executando em uma Conta Pessoal
Crie um usuário no IAM da AWS com a política `AdministratorAccess`, gere uma **Access Key** e configure suas credenciais locais executando o comando abaixo no seu terminal:
```bash
aws configure
   ```

### Cenário B: Executando em um Laboratório AWS (AWS Academy)
Como contas de laboratório fornecem credenciais temporárias que expiram após algumas horas, você **não deve** criar novos usuários. Siga estes passos:
1. No painel do seu curso (Vocareum), ligue o laboratório e clique no botão **AWS Details**.
2. Clique em **Show** ao lado de **AWS CLI** e copie as três chaves temporárias geradas.
3. No seu computador local, crie um arquivo chamado **terraform.tfvars** dentro da pasta infra/ e cole as variáveis temporárias:
```bash
lab_access_key     = "ASIAXXXXXXXXXXXXXXXX"
lab_secret_key     = "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"
lab_session_token  = "IQoJb3JpZ2luX2VjEFAaCXVzLWVhc3QtMSJH..."
   ```
4. configure o aws CLI com essas mesmas variaveis.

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

##### Aviso de Replicação Temporária (Laboratório): Em contas novas ou laboratórios recém-iniciados da AWS, a sincronização de políticas de confiança de roles pode sofrer um pequeno atraso. Se a criação da Lambda falhar na primeira tentativa com a mensagem cannot be assumed by Lambda, aguarde 30 a 60 segundos e execute novamente terraform apply tfplan.


O processo leva poucos minutos para ser concluído (pois tabelas do DynamoDB são provisionadas de forma instantânea). Ao final, o terminal exibirá as variáveis de saída (outputs) contendo o DNS do Load Balancer e o nome da tabela criada no DynamoDB.

---

## 4. Acesso ao Banco de Dados (DynamoDB)

Como o DynamoDB é um serviço serverless baseado em API HTTPS, não há necessidade de executar scripts de inicialização de tabelas ou abrir portas de firewall. Você pode visualizar e interagir com os dados salvos diretamente do seu computador local:

1. Pelo AWS Console: Acesse o serviço DynamoDB no painel da AWS, vá na aba Tables (Tabelas) -> Explore Items para visualizar os Pokémons capturados.
2. Localmente (NoSQL Workbench): Baixe e instale a ferramenta oficial da AWS chamada NoSQL Workbench for DynamoDB.
3. Conexão local: Como você já configurou o AWS CLI localmente no passo 2 com as credenciais temporárias do seu laboratório (as quais incluem o AWS_SESSION_TOKEN), o NoSQL Workbench utilizará esse mesmo perfil de credenciais automaticamente para se conectar e visualizar a tabela remotamente no seu monitor.