
# ──────────────────────────────────────────────
# Provider
# ──────────────────────────────────────────────
provider "aws" {
  region = var.aws_region
}

# ──────────────────────────────────────────────
# Variables
# ──────────────────────────────────────────────
variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "us-east-1"
}

variable "db_name" {
  description = "Name of the initial database to create"
  type        = string
  default     = "appdb"
}

variable "db_username" {
  description = "Master username for the RDS instance"
  type        = string
  default     = "admin"
}

variable "instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.medium"
}

variable "allocated_storage" {
  description = "Storage in GB"
  type        = number
  default     = 20
}

variable "engine_version" {
  description = "MySQL engine version"
  type        = string
  default     = "8.0"
}

variable "identifier_prefix" {
  description = "Prefix for the RDS identifier"
  type        = string
  default     = "mysql"
}

# ──────────────────────────────────────────────
# Random Identifier (lowercase alphanumeric, 8 chars)
# ──────────────────────────────────────────────
resource "random_string" "db_id" {
  length  = 8
  lower   = true
  upper   = false
  numeric = true
  special = false
}

# ──────────────────────────────────────────────
# Random Password (16 chars, RDS-compatible)
# ──────────────────────────────────────────────
resource "random_password" "db_password" {
  length           = 16
  special          = true
  special_characters = "!@%^-_=+"   # RDS-safe special chars (no #, $, ", ', \)
  override_special = random_password.db_password.special_characters
}

# ──────────────────────────────────────────────
# RDS MySQL Instance – 20 GB
# ──────────────────────────────────────────────
resource "aws_db_instance" "mysql" {
  identifier        = "${var.identifier_prefix}-${random_string.db_id.result}"
  engine            = "mysql"
  engine_version    = var.engine_version
  instance_class    = var.instance_class
  allocated_storage = var.allocated_storage
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = var.db_name
  username = var.db_username
  password = random_password.db_password.result

  # Networking
  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  publicly_accessible    = false

  # Multi-AZ / Backups
  multi_az               = false
  backup_retention_period = 7
  auto_minor_version_upgrade = true

  # Lifecycle
  skip_final_snapshot = true
  deletion_protection = false

  tags = {
    Name        = "mysql-${random_string.db_id.result}"
    Environment = "default"
    ManagedBy   = "terraform"
  }
}

# ──────────────────────────────────────────────
# VPC Subnet Group (needs at least 2 subnets in 2 AZs)
# ──────────────────────────────────────────────
data "aws_subnets" "default" {
  filter {
    name   = "default-for-region"
    values = ["true"]
  }
}

resource "aws_db_subnet_group" "main" {
  name       = "mysql-${random_string.db_id.result}"
  subnet_ids = data.aws_subnets.default.ids
}

# ──────────────────────────────────────────────
# Security Group for RDS
# ──────────────────────────────────────────────
resource "aws_security_group" "rds" {
  name        = "sg-mysql-${random_string.db_id.result}"
  description = "Allow MySQL inbound traffic"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "MySQL from anywhere (restrict in production)"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "sg-mysql-${random_string.db_id.result}"
  }
}

data "aws_vpc" "default" {
  default = true
}

# ──────────────────────────────────────────────
# Outputs
# ──────────────────────────────────────────────
output "db_endpoint" {
  description = "RDS endpoint (host:port)"
  value       = aws_db_instance.mysql.endpoint
}

output "db_identifier" {
  description = "RDS instance identifier"
  value       = aws_db_instance.mysql.identifier
}

output "db_username" {
  description = "Master username"
  value       = aws_db_instance.mysql.username
}

output "db_password" {
  description = "Master password (sensitive)"
  value       = random_password.db_password.result
  sensitive   = true
}

output "db_name" {
  description = "Initial database name"
  value       = aws_db_instance.mysql.db_name
}