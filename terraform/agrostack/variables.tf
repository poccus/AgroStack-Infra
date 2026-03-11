variable "aws_region" {
  description = "AWS region to deploy resources"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment (dev, staging, prod)"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be one of: dev, staging, prod."
  }
}

variable "key_pair_name" {
  description = "Name of the AWS Key Pair to use for EC2 SSH access"
  type        = string
}

variable "project_name" {
  description = "Project name prefix for resources"
  type        = string
  default     = "agrostack"
}

variable "db_name" {
  description = "PostgreSQL database name"
  type        = string
  default     = "agrostack"
}

variable "db_username" {
  description = "PostgreSQL master username"
  type        = string
  default     = "agrostack"
}

variable "db_password" {
  description = "PostgreSQL master password"
  type        = string
  sensitive   = true
}
