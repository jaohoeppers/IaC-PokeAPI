# -----------------------------------------------------------------------------
# Usuarios
# -----------------------------------------------------------------------------

# Usuário IAM exclusivo do Frontend (Conta Pessoal)
resource "aws_iam_user" "front_uploader" {
  count = local.is_lab ? 0 : 1
  name  = "pokemon-front-uploader"
}

resource "aws_iam_access_key" "front_uploader_key" {
  count = local.is_lab ? 0 : 1
  user  = aws_iam_user.front_uploader[0].name
}

resource "aws_iam_user_policy" "front_sqs_policy" {
  count = local.is_lab ? 0 : 1
  name  = "pokemon-front-sqs-policy"
  user  = aws_iam_user.front_uploader[0].name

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

# Role do Lambda (Conta Pessoal)
resource "aws_iam_role" "lambda_role" {
  count = local.is_lab ? 0 : 1
  name  = "pokemon-lambda-execution-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_vpc" {
  count      = local.is_lab ? 0 : 1
  role       = aws_iam_role.lambda_role[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy_attachment" "lambda_sqs" {
  count      = local.is_lab ? 0 : 1
  role       = aws_iam_role.lambda_role[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaSQSQueueExecutionRole"
}

resource "aws_iam_role_policy_attachment" "lambda_dynamodb" {
  count      = local.is_lab ? 0 : 1
  role       = aws_iam_role.lambda_role[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonDynamoDBFullAccess"
}

resource "aws_iam_role_policy_attachment" "lambda_xray" {
  count      = local.is_lab ? 0 : 1
  role       = aws_iam_role.lambda_role[0].name
  policy_arn = "arn:aws:iam::aws:policy/AWSXRayDaemonWriteAccess"
}

# Perfil de Instância para as EC2 do K3s (Conta Pessoal)
resource "aws_iam_role" "k3s_role" {
  count = local.is_lab ? 0 : 1
  name  = "pokemon-k3s-instance-role"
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
  count = local.is_lab ? 0 : 1
  name  = "pokemon-k3s-ssm-policy"
  role  = aws_iam_role.k3s_role[0].id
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
  count = local.is_lab ? 0 : 1
  name  = "pokemon-k3s-instance-profile"
  role  = aws_iam_role.k3s_role[0].name
}

# -----------------------------------------------------------------------------
# Security Groups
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