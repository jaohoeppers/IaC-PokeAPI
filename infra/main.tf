terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# -----------------------------------------------------------------------------
# 1. VARIÁVEIS
# -----------------------------------------------------------------------------
variable "aws_region" {
  type        = string
  default     = "us-east-1"
}

variable "db_name" {
  type        = string
  default     = "pokemon_db"
}

variable "db_user" {
  type        = string
  default     = "postgres_user"
}

variable "db_password" {
  type        = string
  default     = "SenhaSuperSegura123!"
  sensitive   = true
}

# -----------------------------------------------------------------------------
# 2. REDE (VPC, Subnets, Gateways e Roteamento)
# -----------------------------------------------------------------------------
data "aws_availability_zones" "available" {}

resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags                 = { Name = "pokemon-vpc" }
}

resource "aws_internet_gateway" "gw" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "pokemon-igw" }
}

resource "aws_subnet" "public_1" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true
  tags                    = { Name = "pokemon-subnet-public-1" }
}

resource "aws_subnet" "public_2" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.2.0/24"
  availability_zone       = data.aws_availability_zones.available.names[1]
  map_public_ip_on_launch = true
  tags                    = { Name = "pokemon-subnet-public-2" }
}

resource "aws_subnet" "private_1" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.3.0/24"
  availability_zone = data.aws_availability_zones.available.names[0]
  tags              = { Name = "pokemon-subnet-private-1" }
}

resource "aws_subnet" "private_2" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.4.0/24"
  availability_zone = data.aws_availability_zones.available.names[1]
  tags              = { Name = "pokemon-subnet-private-2" }
}

resource "aws_eip" "nat" {
  domain = "vpc"
}

resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public_1.id
  tags          = { Name = "pokemon-nat-gateway" }
  depends_on = [aws_internet_gateway.gw]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.gw.id
  }
}

resource "aws_route_table_association" "pub_1" {
  subnet_id      = aws_subnet.public_1.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "pub_2" {
  subnet_id      = aws_subnet.public_2.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat.id
  }
}

resource "aws_route_table_association" "pvt_1" {
  subnet_id      = aws_subnet.private_1.id
  route_table_id = aws_route_table.private.id
}

resource "aws_route_table_association" "pvt_2" {
  subnet_id      = aws_subnet.private_2.id
  route_table_id = aws_route_table.private.id
}

# -----------------------------------------------------------------------------
# 3. GRUPOS DE SEGURANÇA (Security Groups)
# -----------------------------------------------------------------------------
resource "aws_security_group" "alb_sg" {
  name   = "pokemon-alb-sg"
  vpc_id = aws_vpc.main.id
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "k3s_sg" {
  name   = "pokemon-k3s-sg"
  vpc_id = aws_vpc.main.id
  ingress {
    from_port = 0
    to_port   = 0
    protocol  = "-1"
    self      = true
  }
  ingress {
    from_port       = 31521
    to_port         = 31521
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id]
  }
  ingress {
    from_port   = 6443
    to_port     = 6443
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/16"]
  }
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "lambda_sg" {
  name   = "pokemon-lambda-sg"
  vpc_id = aws_vpc.main.id
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "rds_sg" {
  name   = "pokemon-rds-sg"
  vpc_id = aws_vpc.main.id
  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.lambda_sg.id, aws_security_group.k3s_sg.id]
  }
  ingress {
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# -----------------------------------------------------------------------------
# 4. CREDENCIAIS DO FRONTEND (Usuário IAM Restrito para publicar no SQS)
# -----------------------------------------------------------------------------
resource "aws_iam_user" "front_uploader" {
  name = "pokemon-front-uploader"
}

resource "aws_iam_access_key" "front_uploader_key" {
  user = aws_iam_user.front_uploader.name
}

resource "aws_iam_user_policy" "front_sqs_policy" {
  name = "pokemon-front-sqs-policy"
  user = aws_iam_user.front_uploader.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.pokemon_queue.arn
      }
    ]
  })
}

# -----------------------------------------------------------------------------
# 5. FILA SQS
# -----------------------------------------------------------------------------
resource "aws_sqs_queue" "pokemon_queue" {
  name                       = "pokemon-queue"
  visibility_timeout_seconds = 30
}

# -----------------------------------------------------------------------------
# 6. BANCO DE DADOS (RDS PostgreSQL)
# -----------------------------------------------------------------------------
resource "aws_db_subnet_group" "rds" {
  name       = "pokemon-rds-subnet-group"
  subnet_ids = [aws_subnet.public_1.id, aws_subnet.public_2.id]
}

resource "aws_db_instance" "postgres" {
  identifier             = "pokemon-rds-db"
  allocated_storage      = 20
  engine                 = "postgres"
  engine_version         = "16.3"
  instance_class         = "db.t3.micro"
  db_name                = var.db_name
  username               = var.db_user
  password               = var.db_password
  db_subnet_group_name   = aws_db_subnet_group.rds.name
  vpc_security_group_ids = [aws_security_group.rds_sg.id]
  skip_final_snapshot    = true
  publicly_accessible = true
}

# -----------------------------------------------------------------------------
# 7. PROCESSADOR (AWS Lambda)
# -----------------------------------------------------------------------------
resource "aws_iam_role" "lambda_role" {
  name = "pokemon-lambda-execution-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

# Permissões necessárias para execução do Lambda dentro da VPC e conexão ao SQS
resource "aws_iam_role_policy_attachment" "lambda_vpc" {
  role       = aws_iam_role.lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy_attachment" "lambda_sqs" {
  role       = aws_iam_role.lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaSQSQueueExecutionRole"
}

resource "aws_lambda_function" "pokemon_lambda" {
  filename      = "../back/deployment_package.zip" # Caminho relativo onde o ZIP deve estar criado
  function_name = "pokemon-sqs-consumer"
  role          = aws_iam_role.lambda_role.arn
  handler       = "lambda_function.lambda_handler"
  runtime       = "python3.12"
  timeout       = 10

  vpc_config {
    subnet_ids         = [aws_subnet.private_1.id, aws_subnet.private_2.id]
    security_group_ids = [aws_security_group.lambda_sg.id]
  }

  environment {
    variables = {
      DB_HOST     = aws_db_instance.postgres.address
      DB_NAME     = var.db_name
      DB_USER     = var.db_user
      DB_PASSWORD = var.db_password
      DB_PORT     = "5432"
    }
  }
}

# Mapeamento do Gatilho do SQS para disparar a Lambda
resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = aws_sqs_queue.pokemon_queue.arn
  function_name    = aws_lambda_function.pokemon_lambda.arn
  batch_size       = 10
}

# -----------------------------------------------------------------------------
# 8. SISTEMA DE PARÂMETROS (AWS SSM para interligar K3s Master e Workers de forma autônoma)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "k3s_master_ip" {
  name  = "/k3s/master_ip"
  type  = "String"
  value = "PENDING"
  lifecycle { ignore_changes = [value] }
}

resource "aws_ssm_parameter" "k3s_token" {
  name  = "/k3s/node_token"
  type  = "String"
  value = "PENDING"
  lifecycle { ignore_changes = [value] }
}

# Permissões IAM para as instâncias EC2 do K3s lerem e gravarem no SSM
resource "aws_iam_role" "k3s_role" {
  name = "pokemon-k3s-instance-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "k3s_ssm_policy" {
  name = "pokemon-k3s-ssm-policy"
  role = aws_iam_role.k3s_role.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "ssm:GetParameter",
        "ssm:PutParameter"
      ]
      Resource = "arn:aws:ssm:${var.aws_region}:*:parameter/k3s/*"
    }]
  })
}

resource "aws_iam_instance_profile" "k3s_profile" {
  name = "pokemon-k3s-instance-profile"
  role = aws_iam_role.k3s_role.name
}

# -----------------------------------------------------------------------------
# 9. CLUSTER K3S - MÁQUINA MASTER (EC2 Pública)
# -----------------------------------------------------------------------------
resource "aws_instance" "k3s_master" {
  ami                    = "ami-0c7217cdde317cfec" # Ubuntu 22.04 LTS em us-east-1 (Ajuste se mudar de região)
  instance_type          = "t3.small"             # Recomendado t3.medium para o K3s Server rodar estável
  subnet_id              = aws_subnet.public_1.id
  vpc_security_group_ids = [aws_security_group.k3s_sg.id]
  iam_instance_profile   = aws_iam_instance_profile.k3s_profile.name

  # Este script configura o Master, salva as credenciais no SSM e instala o manifesto do Frontend automaticamente
  user_data = <<-EOF
              #!/bin/bash
              apt-get update -y
              apt-get install curl awscli -y

              # Instala o K3s Server
              curl -sfL https://get.k3s.io | sh -

              # Aguarda a inicialização e extrai o Token do K3s
              sleep 20
              TOKEN=$(cat /var/lib/rancher/k3s/server/node-token)
              
              # Bypassa o IMDSv2 obtendo o IP Privado de forma local e robusta
              PRIVATE_IP=$(hostname -I | awk '{print $1}')

              # Atualiza os dados no SSM Parameter Store para que os Workers leiam
              aws ssm put-parameter --name "/k3s/master_ip" --value "$PRIVATE_IP" --type "String" --overwrite --region ${var.aws_region}
              aws ssm put-parameter --name "/k3s/node_token" --value "$TOKEN" --type "String" --overwrite --region ${var.aws_region}

              # Gera o arquivo de manifesto Kubernetes dinamicamente preenchendo as variáveis reais criadas pelo Terraform
              cat << 'MANIFEST' > /tmp/front-manifest.yaml
              apiVersion: v1
              kind: ConfigMap
              metadata:
                name: front-config
                namespace: default
              data:
                VITE_AWS_REGION: "${var.aws_region}"
                VITE_AWS_SQS_QUEUE_URL: "${aws_sqs_queue.pokemon_queue.url}"
              ---
              apiVersion: v1
              kind: Secret
              metadata:
                name: front-secrets
                namespace: default
              type: Opaque
              stringData:
                VITE_AWS_ACCESS_KEY_ID: "${aws_iam_access_key.front_uploader_key.id}"
                VITE_AWS_SECRET_ACCESS_KEY: "${aws_iam_access_key.front_uploader_key.secret}"
              ---
              apiVersion: apps/v1
              kind: Deployment
              metadata:
                name: front-pokeapi
                namespace: default
              spec:
                replicas: 2
                selector:
                  matchLabels:
                    app: front-pokeapi
                template:
                  metadata:
                    labels:
                      app: front-pokeapi
                  spec:
                    containers:
                    - name: front-container
                      image: jaohoeppers/front_pokeapi:v1.0
                      ports:
                      - containerPort: 3000
                      envFrom:
                      - configMapRef:
                          name: front-config
                      - secretRef:
                          name: front-secrets
                      resources:
                        requests:
                          cpu: "100m"
                          memory: "128Mi"
                        limits:
                          cpu: "250m"
                          memory: "256Mi"
              ---
              apiVersion: v1
              kind: Service
              metadata:
                name: front-pokeapi-service
                namespace: default
              spec:
                type: NodePort
                selector:
                  app: front-pokeapi
                ports:
                  - port: 80
                    targetPort: 3000
                    nodePort: 31521
              MANIFEST

              # Aguarda o Kubernetes API Server aceitar requisições e aplica o manifesto do frontend
              until k3s kubectl get nodes; do sleep 5; done
              k3s kubectl apply -f /tmp/front-manifest.yaml
              EOF

  tags = { Name = "pokemon-k3s-master" }
}

# -----------------------------------------------------------------------------
# 10. CLUSTER K3S - WORKERS (Auto Scaling Group nas Subredes Privadas)
# -----------------------------------------------------------------------------
resource "aws_launch_template" "k3s_worker" {
  name_prefix   = "pokemon-k3s-worker-"
  image_id      = "ami-0c7217cdde317cfec" # Ubuntu 22.04 LTS
  instance_type = "t3.small"

  iam_instance_profile {
    name = aws_iam_instance_profile.k3s_profile.name
  }

  network_interfaces {
    associate_public_ip_address = false
    security_groups             = [aws_security_group.k3s_sg.id]
  }

  # Script de inicialização do Worker: Busca as informações do Master no SSM e conecta-se automaticamente
  user_data = base64encode(<<-EOF
              #!/bin/bash
              
              # Tenta atualizar e instalar. Se falhar (por exemplo, se o NAT ainda estiver subindo), aguarda 5s e tenta novamente.
              until apt-get update -y && apt-get install curl awscli -y; do
                echo "Conectividade ou instalador indisponível. Tentando novamente em 5 segundos..."
                sleep 5
              done

              # Loop para esperar que o Master tenha publicado o IP e o Token no SSM
              while true; do
                MASTER_IP=$(aws ssm get-parameter --name "/k3s/master_ip" --query "Parameter.Value" --output text --region ${var.aws_region})
                TOKEN=$(aws ssm get-parameter --name "/k3s/node_token" --query "Parameter.Value" --output text --region ${var.aws_region})
                
                if [ "$MASTER_IP" != "PENDING" ] && [ "$TOKEN" != "PENDING" ] && [ -n "$MASTER_IP" ]; then
                  break
                fi
                echo "Aguardando inicialização do nó Master..."
                sleep 10
              done

              # Instala o K3s no modo Agent (Worker) e aponta para o nó Master
              curl -sfL https://get.k3s.io | K3S_URL="https://$MASTER_IP:6443" K3S_TOKEN="$TOKEN" sh -
              EOF
  )
}

resource "aws_autoscaling_group" "k3s_asg" {
  name                = "pokemon-k3s-workers-asg"
  vpc_zone_identifier = [aws_subnet.private_1.id, aws_subnet.private_2.id]
  target_group_arns   = [aws_lb_target_group.tg.arn] # Vincula automaticamente os nós criados ao Load Balancer
  min_size            = 1
  max_size            = 4
  desired_capacity    = 2

  launch_template {
    id      = aws_launch_template.k3s_worker.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "pokemon-k3s-worker"
    propagate_at_launch = true
  }
}

# Política de Escalonamento do ASG baseada no hardware (CPU)
resource "aws_autoscaling_policy" "cpu_scaling" {
  name                   = "pokemon-cpu-scaling-policy"
  autoscaling_group_name = aws_autoscaling_group.k3s_asg.name
  policy_type            = "TargetTrackingScaling"
  estimated_instance_warmup = 300

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value     = 70.0
  }
}

# -----------------------------------------------------------------------------
# 11. LOAD BALANCER PÚBLICO (ALB)
# -----------------------------------------------------------------------------
resource "aws_lb" "alb" {
  name               = "pokemon-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_sg.id]
  subnets            = [aws_subnet.public_1.id, aws_subnet.public_2.id]
  tags               = { Name = "pokemon-alb" }
}

resource "aws_lb_target_group" "tg" {
  name     = "pokemon-k3s-target-group"
  port     = 31521 # Porta correspondente ao NodePort exposto no Kubernetes
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    path                = "/"
    port                = "31521"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 3
    unhealthy_threshold = 3
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.alb.arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.tg.arn
  }
}