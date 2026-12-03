
terraform {
  required_version = ">= 1.3"
  required_providers {
    aws    = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

# ------------------------------------------------------------------
# Providers
# ------------------------------------------------------------------
provider "aws" {
  region = var.region
}

provider "random" {}

# ------------------------------------------------------------------
# Data sources – default VPC and its subnets
# ------------------------------------------------------------------
data "aws_vpc" "default" {
  default = true
}

data "aws_subnet_ids" "default" {
  vpc_id = data.aws_vpc.default.id
}

# ------------------------------------------------------------------
# Random resources – DB identifier and password
# ------------------------------------------------------------------
resource "random_string" "db_identifier" {
  length  = 8
  upper   = false
  special = false
}

resource "random_password" "db_password" {
  length           = 16
  override_characters = "!@#$%^&*()-_=+[]{}<>?"
  special          = true
  upper            = true
  lower            = true
  number           = true
}

# ------------------------------------------------------------------
# Security group for RDS
# ------------------------------------------------------------------
resource "aws_security_group" "rds" {
  name        = "rds-sg-${random_string.db_identifier.result}"
  description = "Security group for RDS instance"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description      = "Allow inbound DB traffic"
    from_port        = var.port
    to_port          = var.port
    protocol         = "tcp"
    cidr_blocks      = ["0.0.0.0/0"]
  }

  egress {
    description      = "Allow all outbound traffic"
    from_port        = 0
    to_port          = 0
    protocol         = "-1"
    cidr_blocks      = ["0.0.0.0/0"]
  }

  tags = {
    Name = "rds-sg-${random_string.db_identifier.result}"
  }
}

# ------------------------------------------------------------------
# DB subnet group
# ------------------------------------------------------------------
resource "aws_db_subnet_group" "default" {
  name       = "db-subnet-group-${random_string.db_identifier.result}"
  subnet_ids = data.aws_subnet_ids.default.ids

  tags = {
    Name = "db-subnet-group-${random_string.db_identifier.result}"
  }
}

# ------------------------------------------------------------------
# RDS instance
# ------------------------------------------------------------------
resource "aws_db_instance" "default" {
  identifier              = random_string.db_identifier.result
  engine                  = var.engine
  engine_version          = var.engine_version
  instance_class          = var.instance_class
  allocated_storage       = var.allocated_storage
  username                = var.username
  password                = random_password.db_password.result
  db_subnet_group_name    = aws_db_subnet_group.default.name
  vpc_security_group_ids  = [aws_security_group.rds.id]
  skip_final_snapshot     = true
  publicly_accessible     = false
  port                    = var.port

  tags = {
    Name = "rds-${random_string.db_identifier.result}"
  }
}

# ------------------------------------------------------------------
# Variables
# ------------------------------------------------------------------
variable "region" {
  description = "AWS region to deploy resources in"
  type        = string
  default     = "us-east-1"
}

variable "engine" {
  description = "Database engine"
  type        = string
  default     = "postgres"
}

variable "engine_version" {
  description = "Database engine version"
  type        = string
  default     = "15.3"
}

variable "instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "allocated_storage" {
  description = "Allocated storage in GB"
  type        = number
  default     = 20
}

variable "username" {
  description = "Master username for the database"
  type        = string
  default     = "admin"
}

variable "port" {
  description = "Database port"
  type        = number
  default     = 5432
}

# ------------------------------------------------------------------
# Outputs
# ------------------------------------------------------------------
output "db_endpoint" {
  description = "Endpoint address of the RDS instance"
  value       = aws_db_instance.default.endpoint
}

output "db_username" {
  description = "Master username"
  value       = var.username
}

output "db_password" {
  description = "Master password (generated)"
  value       = random_password.db_password.result
  sensitive   = true
}