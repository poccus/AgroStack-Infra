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
