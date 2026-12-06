
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.5"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = var.project_name
      ManagedBy   = "terraform"
      Environment = var.environment
    }
  }
}

# ──────────────────────────────────────────────
# Variables
# ──────────────────────────────────────────────
variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project prefix used in names and tags"
  type        = string
  default     = "secure-rds"
}

variable "environment" {
  description = "Deployment environment label"
  type        = string
  default     = "dev"
}

variable "db_name" {
  description = "Initial database name"
  type        = string
  default     = "appdb"
}

variable "db_username" {
  description = "Master username for the RDS instance"
  type        = string
  default     = "appadmin"
}

variable "instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "allocated_storage" {
  description = "Storage in GB"
  type        = number
  default     = 20
}

variable "backup_retention_days" {
  description = "Automated backup retention in days"
  type        = number
  default     = 7
}

# ──────────────────────────────────────────────
# Random identifiers & secrets
# ──────────────────────────────────────────────
resource "random_string" "db_suffix" {
  length  = 8
  lower   = true
  upper   = false
  numeric = false
  special = false
}

resource "random_password" "db_master" {
  length           = 20
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

# ──────────────────────────────────────────────
# Networking – private VPC
# ──────────────────────────────────────────────
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}

resource "aws_subnet" "private_a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.1.0/24"
  availability_zone = "${var.aws_region}a"

  tags = {
    Name = "${var.project_name}-subnet-a"
  }
}

resource "aws_subnet" "private_b" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.2.0/24"
  availability_zone = "${var.aws_region}b"

  tags = {
    Name = "${var.project_name}-subnet-b"
  }
}

# ──────────────────────────────────────────────
# RDS Subnet Group
# ──────────────────────────────────────────────
resource "aws_db_subnet_group" "main" {
  name       = "${var.project_name}-db-sg"
  subnet_ids = [aws_subnet.private_a.id, aws_subnet.private_b.id]

  tags = {
    Name = "${var.project_name}-db-sg"
  }
}

# ──────────────────────────────────────────────
# Security Group – least privilege (no inbound)
# ──────────────────────────────────────────────
resource "aws_security_group" "rds" {
  name        = "${var.project_name}-rds-sg"
  description = "RDS – restrict inbound to trusted sources only"
  vpc_id      = aws_vpc.main.id

  # No inbound rules by default.
  # Add rules explicitly when a consumer is identified, e.g.:
  #
  # ingress {
  #   description = "MySQL from app tier"
  #   from_port   = 3306
  #   to_port     = 3306
  #   protocol    = "tcp"
  #   cidr_blocks = ["10.0.10.0/24"]
  # }

  # Egress restricted to VPC CIDR only (no unrestricted 0.0.0.0/0)
  egress {
    description = "Allow outbound to VPC only"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["10.0.0.0/16"]
  }

  tags = {
    Name = "${var.project_name}-rds-sg"
  }
}

# ──────────────────────────────────────────────
# RDS Instance
# ──────────────────────────────────────────────
resource "aws_db_instance" "main" {
  identifier        = "rds-${random_string.db_suffix.result}"
  engine            = "mysql"
  engine_version    = "8.0"
  instance_class    = var.instance_class
  allocated_storage = var.allocated_storage
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = var.db_name
  username = var.db_username
  password = random_password.db_master.result

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  publicly_accessible    = false

  # IAM Database Authentication
  iam_database_authentication_enabled = true

  # Availability & durability
  multi_az                     = false
  backup_retention_period      = var.backup_retention_days
  auto_minor_version_upgrade   = true
  deletion_protection          = true
  skip_final_snapshot          = false
  final_snapshot_identifier    = "final-${random_string.db_suffix.result}"

  # Observability – CloudWatch log export
  cloudwatch_logs_export_configuration = ["error", "slowquery"]

  # Observability – Performance Insights
  performance_insights_enabled        = true
  performance_insights_retention_period = 7
  monitoring_interval                 = 0

  # Lifecycle
  apply_immediately = false

  tags = {
    Name = "${var.project_name}-rds"
  }
}

# ──────────────────────────────────────────────
# Outputs
# ──────────────────────────────────────────────
output "db_endpoint" {
  description = "RDS connection endpoint"
  value       = aws_db_instance.main.endpoint
}

output "db_identifier" {
  description = "RDS instance identifier"
  value       = aws_db_instance.main.identifier
}

output "db_username" {
  description = "Master username"
  value       = var.db_username
}

output "db_password" {
  description = "Master password (sensitive – stored in state only)"
  value       = random_password.db_master.result
  sensitive   = true
}

output "db_name" {
  description = "Initial database name"
  value       = var.db_name
}