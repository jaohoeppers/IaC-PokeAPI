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
# 1. VERIFICAÇÃO DINÂMICA DE AMBIENTE (Laboratório vs Conta Pessoal)
# -----------------------------------------------------------------------------
locals {
  # Retorna true se um session token de laboratorio for provido
  is_lab = var.lab_session_token != "" && var.lab_session_token != null

  # Seleciona de forma automatica as credenciais corretas para o manifesto do frontend
  front_access_key    = local.is_lab ? var.lab_access_key : aws_iam_access_key.front_uploader_key[0].id
  front_secret_key    = local.is_lab ? var.lab_secret_key : aws_iam_access_key.front_uploader_key[0].secret
  front_session_token = local.is_lab ? var.lab_session_token : ""

  # Resolve o NOME do Instance Profile de forma compativel com a API do EC2
  instance_profile_name = local.is_lab ? "LabInstanceProfile" : aws_iam_instance_profile.k3s_profile[0].name
}

# Obtém dinamicamente o ID da conta AWS ativa
data "aws_caller_identity" "current" {}

# -----------------------------------------------------------------------------
# FILA SQS
# -----------------------------------------------------------------------------
resource "aws_sqs_queue" "pokemon_queue" {
  name                       = "pokemon-queue"
  visibility_timeout_seconds = 30
}

# -----------------------------------------------------------------------------
# BANCO DE DADOS (Amazon DynamoDB - Distribuído nativamente em Multi-AZ)
# -----------------------------------------------------------------------------
resource "aws_dynamodb_table" "pokemons" {
  name         = "pokemons"
  billing_mode = "PAY_PER_REQUEST" 
  hash_key     = "id"              

  attribute {
    name = "id"
    type = "N"
  }

  tags = { Name = "pokemon-dynamodb-table" }
}

# -----------------------------------------------------------------------------
# PROCESSADOR (AWS Lambda usando o LabRole)
# -----------------------------------------------------------------------------
resource "aws_lambda_function" "pokemon_lambda" {
  filename      = "../back/deployment_package.zip"
  function_name = "pokemon-sqs-consumer"
  
  # Escolhe dinamicamente entre LabRole (Se laboratorio) ou a Custom Role (Se pessoal)
  role          = local.is_lab ? "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/LabRole" : aws_iam_role.lambda_role[0].arn
  
  handler       = "lambda_function.lambda_handler"
  runtime       = "python3.12"
  timeout       = 10

  vpc_config {
    subnet_ids         = [aws_subnet.private_1.id, aws_subnet.private_2.id]
    security_group_ids = [aws_security_group.lambda_sg.id]
  }

  environment {
    variables = {
      TABLE_NAME = aws_dynamodb_table.pokemons.name
    }
  }

  tracing_config {
    mode = "Active"
  }
}

resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = aws_sqs_queue.pokemon_queue.arn
  function_name    = aws_lambda_function.pokemon_lambda.arn
  batch_size       = 10
}

# -----------------------------------------------------------------------------
# SISTEMA DE PARÂMETROS (AWS SSM)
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

# -----------------------------------------------------------------------------
# CLUSTER K3S - MÁQUINA MASTER (EC2 Pública com LabInstanceProfile)
# -----------------------------------------------------------------------------
resource "aws_instance" "k3s_master" {
  ami                    = "ami-0c7217cdde317cfec" # Ubuntu 22.04 LTS
  instance_type          = "t3.small"
  subnet_id              = aws_subnet.public_1.id
  vpc_security_group_ids = [aws_security_group.k3s_sg.id]
  
  # Alterado para ler o NOME do perfil
  iam_instance_profile   = local.instance_profile_name

  # Script de inicialização resiliente do Master
  user_data = <<-EOF
              #!/bin/bash
              
              until apt-get update -y && apt-get install curl awscli -y; do
                echo "Conectividade indisponível ou instalador bloqueado. Tentando novamente..."
                sleep 5
              done

              curl -sfL https://get.k3s.io | sh -

              sleep 20
              TOKEN=$(cat /var/lib/rancher/k3s/server/node-token)
              PRIVATE_IP=$(hostname -I | awk '{print $1}')

              aws ssm put-parameter --name "/k3s/master_ip" --value "$PRIVATE_IP" --type "String" --overwrite --region ${var.aws_region}
              aws ssm put-parameter --name "/k3s/node_token" --value "$TOKEN" --type "String" --overwrite --region ${var.aws_region}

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
                VITE_AWS_ACCESS_KEY_ID: "${local.front_access_key}"
                VITE_AWS_SECRET_ACCESS_KEY: "${local.front_secret_key}"
                VITE_AWS_SESSION_TOKEN: "${local.front_session_token}"
              ---
              apiVersion: apps/v1
              kind: Deployment
              metadata:
                name: front-pokeapi
                namespace: default
              spec:
                replicas: 1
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
                      image: jaohoeppers/front_pokeapi:v1.8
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

              until k3s kubectl get nodes; do sleep 5; done
              k3s kubectl apply -f /tmp/front-manifest.yaml
              EOF

  tags = { Name = "pokemon-k3s-master" }
}

# -----------------------------------------------------------------------------
# CLUSTER K3S - WORKERS (Auto Scaling Group com LabInstanceProfile)
# -----------------------------------------------------------------------------
resource "aws_launch_template" "k3s_worker" {
  name_prefix   = "pokemon-k3s-worker-"
  image_id      = "ami-0c7217cdde317cfec" # Ubuntu 22.04 LTS
  instance_type = "t3.small"

  # Alterado de "arn" para "name" para receber o nome compativel
  iam_instance_profile {
    name = local.instance_profile_name
  }

  network_interfaces {
    associate_public_ip_address = false
    security_groups             = [aws_security_group.k3s_sg.id]
  }

  user_data = base64encode(<<-EOF
              #!/bin/bash
              
              until apt-get update -y && apt-get install curl awscli -y; do
                echo "Conectividade indisponível ou instalador bloqueado. Tentando novamente..."
                sleep 5
              done

              while true; do
                MASTER_IP=$(aws ssm get-parameter --name "/k3s/master_ip" --query "Parameter.Value" --output text --region ${var.aws_region})
                TOKEN=$(aws ssm get-parameter --name "/k3s/node_token" --query "Parameter.Value" --output text --region ${var.aws_region})
                
                if [ "$MASTER_IP" != "PENDING" ] && [ "$TOKEN" != "PENDING" ] && [ -n "$MASTER_IP" ]; then
                  break
                fi
                echo "Aguardando inicialização do nó Master..."
                sleep 10
              done

              curl -sfL https://get.k3s.io | K3S_URL="https://$MASTER_IP:6443" K3S_TOKEN="$TOKEN" sh -
              EOF
  )
}

resource "aws_autoscaling_group" "k3s_asg" {
  name                = "pokemon-k3s-workers-asg"
  vpc_zone_identifier = [aws_subnet.private_1.id, aws_subnet.private_2.id]
  target_group_arns   = [aws_lb_target_group.tg.arn]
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

resource "aws_autoscaling_policy" "cpu_scaling" {
  name                   = "pokemon-cpu-scaling-policy"
  autoscaling_group_name = aws_autoscaling_group.k3s_asg.name
  policy_type            = "TargetTrackingScaling"
  estimated_instance_warmup = 300

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value              = 70.0
  }
}


# -----------------------------------------------------------------------------
# LOAD BALANCER PÚBLICO (ALB)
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
  port     = 31521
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

# -----------------------------------------------------------------------------
# ALARMES DE OBSERVABILIDADE (CloudWatch Metrics & Alarms)
# -----------------------------------------------------------------------------

# Alarme para monitorar congestionamento na fila do SQS
resource "aws_cloudwatch_metric_alarm" "sqs_congestion" {
  alarm_name          = "pokemon-sqs-congestion-alarm"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "1"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  namespace           = "AWS/SQS"
  period              = "120" # 2 minutos
  statistic           = "Maximum"
  threshold           = "10"  # Dispara se houver mais de 10 mensagens acumuladas
  alarm_description   = "Alerta se a fila de Pokemons estiver acumulando mensagens sem processar."
  
  dimensions = {
    QueueName = aws_sqs_queue.pokemon_queue.name
  }
}

# Alarme para monitorar erros de execucao no Lambda
resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  alarm_name          = "pokemon-lambda-error-alarm"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "1"
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = "60" # 1 minuto
  statistic           = "Sum"
  threshold           = "0"  # Dispara com qualquer erro acima de 0
  alarm_description   = "Alerta se houver alguma falha ou excecao durante o salvamento de dados no DynamoDB."
  
  dimensions = {
    FunctionName = aws_lambda_function.pokemon_lambda.function_name
  }
}