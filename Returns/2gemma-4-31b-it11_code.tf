
# Provider Configuration
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# Variables with default values
variable "aws_region" {
  description = "The AWS region to deploy the resources in"
  type        = string
  default     = "us-east-1"
}

variable "db_username" {
  description = "The master username for the MySQL database"
  type        = string
  default     = "admin"
}

variable "db_storage_gb" {
  description = "The allocated storage in GB"
  type        = number
  default     = 20
}

variable "db_instance_class" {
  description = "The instance type for the RDS instance"
  type        = string
  default     = "db.t3.micro"
}

# Generate a random ID to ensure the DB instance identifier is unique
resource "random_id" "db_id" {
  byte_length = 4
}

# Generate a random password for the master user
resource "random_password" "db_password" {
  length           = 16
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

# Security Group to allow MySQL access
resource "aws_security_group" "mysql_sg" {
  name        = "mysql-security-group-${random_id.db_id.hex}"
  description = "Allow inbound MySQL traffic"

  ingress {
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Open to all for demonstration; restrict in production
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# MySQL RDS Instance
resource "aws_db_instance" "mysql_db" {
  identifier           = "mysql-instance-${random_id.db_id.hex}"
  allocated_storage    = var.db_storage_gb
  storage_type         = "gp2"
  engine               = "mysql"
  engine_version       = "8.0"
  instance_class       = var.db_instance_class
  username             = var.db_username
  password             = random_password.db_password.result
  parameter_group_name = "default.mysql8.0"
  
  # Network and Security
  vpc_security_group_ids = [aws_security_group.mysql_sg.id]
  publicly_accessible    = true
  skip_final_snapshot    = true

  tags = {
    Name = "TerraformAI-MySQL-Instance"
  }
}

# Outputs to provide connection details
output "db_endpoint" {
  description = "The connection endpoint for the MySQL database"
  value       = aws_db_instance.mysql_db.endpoint
}

output "db_username" {
  description = "The master username"
  value       = var.db_username
}

output "db_password" {
  description = "The randomly generated master password"
  value       = random_password.db_password.result
  sensitive   = true
}