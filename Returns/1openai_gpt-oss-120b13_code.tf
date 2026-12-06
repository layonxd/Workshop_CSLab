
#########################
# Provider Configuration #
#########################
terraform {
  required_version = ">= 1.5.0"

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

#################
# Input Variables #
#################
variable "aws_region" {
  description = "AWS region to deploy resources in."
  type        = string
  default     = "us-east-1"
}

variable "db_name" {
  description = "Initial database name."
  type        = string
  default     = "mydb"
}

variable "db_instance_class" {
  description = "RDS instance class."
  type        = string
  default     = "db.t3.micro"
}

variable "allocated_storage" {
  description = "Allocated storage in GB."
  type        = number
  default     = 20
}

variable "engine_version" {
  description = "PostgreSQL engine version."
  type        = string
  default     = "15.5"
}

variable "backup_retention_period" {
  description = "Number of days to retain backups."
  type        = number
  default     = 7
}

variable "environment" {
  description = "Environment tag (e.g., dev, prod)."
  type        = string
  default     = "dev"
}

#########################
# Data Sources (VPC)    #
#########################
data "aws_vpc" "default" {
  default = true
}

data "aws_subnet_ids" "default" {
  vpc_id = data.aws_vpc.default.id
}

#########################
# Random Resources      #
#########################
resource "random_pet" "db_id" {
  length    = 2
  separator = "-"
  prefix    = "rds"
}

resource "random_password" "master_pwd" {
  length               = 16
  special              = true
  override_characters  = "!@#$%^&*()-_=+[]{}<>?"
}

#########################
# Security Group        #
#########################
resource "aws_security_group" "rds_sg" {
  name        = "${random_pet.db_id.id}-sg"
  description = "Security group for RDS instance – allows PostgreSQL from within VPC"
  vpc_id      = data.aws_vpc.default.id

  # Ingress – allow PostgreSQL from any resource inside the VPC
  ingress {
    description = "PostgreSQL from VPC CIDR"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }

  # Egress – restrict to the VPC CIDR only (least‑privilege)
  egress {
    description = "Outbound traffic limited to VPC"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }

  tags = {
    Name        = "${random_pet.db_id.id}-sg"
    Environment = var.environment
  }
}

#########################
# DB Subnet Group       #
#########################
resource "aws_db_subnet_group" "rds_subnet" {
  name       = "${random_pet.db_id.id}-subnet"
  subnet_ids = data.aws_subnet_ids.default.ids
  description = "Subnet group for RDS instance (private subnets only)."

  tags = {
    Name        = "${random_pet.db_id.id}-subnet"
    Environment = var.environment
  }
}

#########################
# Parameter Group (Logging) #
#########################
resource "aws_db_parameter_group" "postgres_logging" {
  name        = "${random_pet.db_id.id}-pg-params"
  family      = "postgres15"
  description = "Custom parameter group to enable PostgreSQL logging."

  parameter {
    name  = "log_min_messages"
    value = "warning"
  }

  parameter {
    name  = "log_min_error_statement"
    value = "error"
  }

  parameter {
    name  = "log_statement"
    value = "none"
  }

  tags = {
    Name        = "${random_pet.db_id.id}-pg-params"
    Environment = var.environment
  }
}

#########################
# RDS Instance          #
#########################
resource "aws_db_instance" "postgres" {
  identifier               = random_pet.db_id.id
  engine                   = "postgres"
  engine_version           = var.engine_version
  instance_class           = var.db_instance_class
  allocated_storage        = var.allocated_storage
  name                     = var.db_name
  username                 = "admin"
  password                 = random_password.master_pwd.result
  db_subnet_group_name     = aws_db_subnet_group.rds_subnet.name
  vpc_security_group_ids   = [aws_security_group.rds_sg.id]

  # Security & reliability
  publicly_accessible      = false
  storage_encrypted        = true
  iam_database_authentication = true

  backup_retention_period  = var.backup_retention_period
  backup_window            = "03:00-04:00"
  maintenance_window       = "Sun:05:00-Sun:06:00"
  deletion_protection      = false
  skip_final_snapshot      = false
  final_snapshot_identifier = "${random_pet.db_id.id}-final-snapshot"

  # Observability
  enabled_cloudwatch_logs_exports = ["postgresql"]
  performance_insights_enabled    = true
  parameter_group_name            = aws_db_parameter_group.postgres_logging.name

  # Monitoring (default CloudWatch metrics)
  monitoring_interval = 0

  # Tags
  tags = {
    Name        = random_pet.db_id.id
    Environment = var.environment
  }
}

#########################
# Outputs               #
#########################
output "rds_endpoint" {
  description = "Endpoint address of the RDS instance."
  value       = aws_db_instance.postgres.endpoint
}

output "rds_port" {
  description = "Port of the RDS instance."
  value       = aws_db_instance.postgres.port
}

output "rds_username" {
  description = "Master username for the RDS instance."
  value       = aws_db_instance.postgres.username
}

# NOTE: The generated password is intentionally not outputted to avoid exposing secrets.