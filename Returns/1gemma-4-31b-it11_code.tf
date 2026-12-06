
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
  region = "us-east-1"
}

# Variables with default values
variable "db_username" {
  description = "The username for the master DB user"
  type        = string
  default     = "terraform_admin"
}

variable "db_name" {
  description = "The name of the database to create"
  type        = string
  default     = "myappdb"
}

# Generate a random ID for the RDS instance identifier to ensure uniqueness
resource "random_id" "rds_id" {
  byte_length = 4
}

# Generate a random password for the database
resource "random_password" "rds_password" {
  length           = 16
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

# Security Group to allow access to the RDS instance
resource "aws_security_group" "rds_sg" {
  name        = "rds-security-group-${random_id.rds_id.hex}"
  description = "Allow inbound traffic to RDS"

  ingress {
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # In production, limit this to specific IP ranges
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "rds-sg-${random_id.rds_id.hex}"
  }
}

# RDS Instance Configuration
resource "aws_db_instance" "postgres" {
  identifier           = "postgres-db-${random_id.rds_id.hex}"
  allocated_storage    = 20
  storage_type         = "gp2"
  engine               = "postgres"
  engine_version       = "15"
  instance_class       = "db.t3.micro" # Free tier eligible
  db_name              = var.db_name
  username             = var.db_username
  password             = random_password.rds_password.result
  parameter_group_name = "default.postgres15"
  skip_final_snapshot  = true
  publicly_accessible  = true
  vpc_security_group_ids = [aws_security_group.rds_sg.id]

  tags = {
    Name = "RDS-Postgres-Instance"
  }
}

# Outputs to retrieve the connection details
output "rds_hostname" {
  description = "The connection endpoint for the RDS instance"
  value       = aws_db_instance.postgres.endpoint
}

output "rds_username" {
  description = "The username for the RDS instance"
  value       = var.db_username
}

output "rds_password" {
  description = "The generated password for the RDS instance"
  value       = random_password.rds_password.result
  sensitive   = true
}

output "rds_identifier" {
  description = "The unique identifier of the RDS instance"
  value       = aws_db_instance.postgres.identifier
}