terraform {
  required_version = ">= 1.7"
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

# ─── S3 Bucket ──────────────────────────────────────────────────────────────

resource "aws_s3_bucket" "agrostack_uploads" {
  bucket = "agrostack-uploads-${var.environment}"

  tags = {
    Name        = "agrostack-uploads-${var.environment}"
    Environment = var.environment
    Project     = "AgroStack"
  }
}

resource "aws_s3_bucket_versioning" "agrostack_uploads" {
  bucket = aws_s3_bucket.agrostack_uploads.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "agrostack_uploads" {
  bucket = aws_s3_bucket.agrostack_uploads.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "agrostack_uploads" {
  bucket = aws_s3_bucket.agrostack_uploads.id

  rule {
    id     = "transition-to-ia"
    status = "Enabled"

    transition {
      days          = 90
      storage_class = "STANDARD_IA"
    }
  }
}

# ─── IAM Role for EC2 ────────────────────────────────────────────────────────

resource "aws_iam_role" "agrostack_ec2_role" {
  name = "agrostack-ec2-role-${var.environment}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
    }]
  })

  tags = {
    Name        = "agrostack-ec2-role-${var.environment}"
    Environment = var.environment
    Project     = "AgroStack"
  }
}

resource "aws_iam_role_policy" "agrostack_s3_policy" {
  name = "agrostack-s3-access-${var.environment}"
  role = aws_iam_role.agrostack_ec2_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.agrostack_uploads.arn,
          "${aws_s3_bucket.agrostack_uploads.arn}/*"
        ]
      }
    ]
  })
}

resource "aws_iam_instance_profile" "agrostack_ec2_profile" {
  name = "agrostack-ec2-profile-${var.environment}"
  role = aws_iam_role.agrostack_ec2_role.name
}

# ─── Security Group ──────────────────────────────────────────────────────────

resource "aws_security_group" "agrostack_sg" {
  name        = "agrostack-sg-${var.environment}"
  description = "Security group for AgroStack EC2 instance"

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "App HTTP"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "agrostack-sg-${var.environment}"
    Environment = var.environment
    Project     = "AgroStack"
  }
}

# ─── EC2 Instance ─────────────────────────────────────────────────────────────

data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_instance" "agrostack_app" {
  ami                    = data.aws_ami.amazon_linux_2023.id
  instance_type          = "t2.micro"
  key_name               = var.key_pair_name
  iam_instance_profile   = aws_iam_instance_profile.agrostack_ec2_profile.name
  vpc_security_group_ids = [aws_security_group.agrostack_sg.id]

  user_data = <<-EOF
    #!/bin/bash
    set -e

    # Install Java 21
    dnf install -y java-21-amazon-corretto-headless

    # Create app directory
    mkdir -p /opt/agrostack
    chown ec2-user:ec2-user /opt/agrostack

    # Create systemd service
    cat > /etc/systemd/system/agrostack.service <<SERVICE
    [Unit]
    Description=AgroStack Service
    After=network.target

    [Service]
    Type=simple
    User=ec2-user
    WorkingDirectory=/opt/agrostack
    ExecStart=/usr/bin/java -jar /opt/agrostack/agrostack-service.jar
    Restart=on-failure
    RestartSec=10
    StandardOutput=journal
    StandardError=journal
    Environment=AWS_REGION=${var.aws_region}
    Environment=AWS_S3_BUCKET=agrostack-uploads-${var.environment}
    Environment=DATABASE_URL=jdbc:postgresql://${aws_db_instance.postgres.endpoint}/${var.db_name}
    Environment=DB_DRIVER=org.postgresql.Driver
    Environment=DB_USERNAME=${var.db_username}
    Environment=DB_PASSWORD=${var.db_password}

    [Install]
    WantedBy=multi-user.target
    SERVICE

    systemctl daemon-reload
    systemctl enable agrostack
  EOF

  tags = {
    Name        = "agrostack-app-${var.environment}"
    Environment = var.environment
    Project     = "AgroStack"
  }
}

# ─── Default VPC Data Sources ─────────────────────────────────────────────────

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# ─── DB Subnet Group ──────────────────────────────────────────────────────────

resource "aws_db_subnet_group" "main" {
  name       = "${var.project_name}-${var.environment}-db-subnet-group"
  subnet_ids = data.aws_subnets.default.ids

  tags = {
    Name = "${var.project_name}-${var.environment}-db-subnet-group"
  }
}

# ─── RDS Security Group ───────────────────────────────────────────────────────

resource "aws_security_group" "rds" {
  name        = "${var.project_name}-${var.environment}-rds-sg"
  description = "Allow PostgreSQL from EC2"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.agrostack_sg.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-rds-sg"
  }
}

# ─── RDS PostgreSQL Instance (Free Tier) ─────────────────────────────────────

resource "aws_db_instance" "postgres" {
  identifier        = "${var.project_name}-${var.environment}-db"
  engine            = "postgres"
  engine_version    = "16.3"
  instance_class    = "db.t3.micro"
  allocated_storage = 20
  storage_type      = "gp2"

  db_name  = var.db_name
  username = var.db_username
  password = var.db_password

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]

  skip_final_snapshot     = true
  publicly_accessible     = false
  multi_az                = false
  deletion_protection     = false
  backup_retention_period = 7

  tags = {
    Name        = "${var.project_name}-${var.environment}-db"
    Environment = var.environment
    Project     = var.project_name
  }
}
