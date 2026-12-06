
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

# --- Variables ---

variable "db_username" {
  description = "Username for the master DB user"
  type        = string
  default     = "dbadmin"
}

variable "db_instance_class" {
  description = "The instance type of the RDS instance"
  type        = string
  default     = "db.t3.micro"
}

variable "allocated_storage" {
  description = "The allocated storage in gigabytes"
  type        = number
  default     = 20
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "environment" {
  description = "Environment tag"
  type        = string
  default     = "Production"
}

# --- Randomization ---

resource "random_id" "db_id" {
  byte_length = 4
}

resource "random_password" "db_password" {
  length           = 16
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

# --- Networking ---

resource "aws_vpc" "rds_vpc" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name        = "rds-secure-vpc"
    Environment = var.environment
    ManagedBy   = "TerraformAI"
  }
}

# VPC Flow Logs for Observability
resource "aws_s3_bucket" "flow_logs_bucket" {
  bucket = "rds-flow-logs-${random_id.db_id.hex}-us-east-1"

  tags = {
    Name        = "RDS VPC Flow Logs Bucket"
    Environment = var.environment
  }
}

resource "aws_s3_bucket_public_access_block" "flow_logs_bucket_access" {
  bucket = aws_s3_bucket.flow_logs_bucket.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_flow_log" "vpc_flow_log" {
  log_destination      = aws_s3_bucket.flow_logs_bucket.arn
  log_destination_type = "s3"
  traffic_type         = "ALL"
  vpc_id               = aws_vpc.rds_vpc.id

  tags = {
    Name = "rds-vpc-flow-log"
  }
}

resource "aws_subnet" "rds_subnet_1" {
  vpc_id            = aws_vpc.rds_vpc.id
  cidr_block        = "10.0.1.0/24"
  availability_zone = "us-east-1a"

  tags = {
    Name = "rds-private-subnet-1"
  }
}

resource "aws_subnet" "rds_subnet_2" {
  vpc_id            = aws_vpc.rds_vpc.id
  cidr_block        = "10.0.2.0/24"
  availability_zone = "us-east-1b"

  tags = {
    Name = "rds-private-subnet-2"
  }
}

resource "aws_db_subnet_group" "rds_subnet_group" {
  name       = "rds-subnet-group-${random_id.db_id.hex}"
  subnet_ids = [aws_subnet.rds_subnet_1.id, aws_subnet.rds_subnet_2.id]

  tags = {
    Name = "RDS Subnet Group"
  }
}

resource "aws_security_group" "rds_sg" {
  name        = "rds-security-group-${random_id.db_id.hex}"
  description = "Allow PostgreSQL traffic from within VPC"
  vpc_id      = aws_vpc.rds_vpc.id

  ingress {
    description = "Allow PostgreSQL inbound from VPC CIDR"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "Restrict egress to VPC CIDR only to prevent unrestricted outbound access"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [var.vpc_cidr]
  }

  tags = {
    Name = "RDS Security Group"
  }
}

# --- RDS Instance ---

resource "aws_db_instance" "postgres" {
  identifier           = "postgres-db-${random_id.db_id.hex}"
  engine               = "postgres"
  engine_version       = "15.4"
  instance_class       = var.db_instance_class
  allocated_storage    = var.allocated_storage
  storage_type         = "gp3"
  
  db_name              = "myappdb"
  username             = var.db_username
  password             = random_password.db_password.result
  
  db_subnet_group_name   = aws_db_subnet_group.rds_subnet_group.name
  vpc_security_group_ids = [aws_security_group.rds_sg.id]
  
  # Security & Protection
  publicly_accessible  = false
  storage_encrypted    = true
  skip_final_snapshot  = true 
  
  # Access Control: Enable IAM Database Authentication
  iam_database_authentication_enabled = true
  
  # Backups & Maintenance
  backup_retention_period = 7
  backup_window           = "03:00-04:00"
  maintenance_window      = "Mon:00:00-Mon:03:00"

  # Logging
  enabled_cloudwatch_logs_exports = ["postgresql", "upgrade"]

  tags = {
    Name        = "Secure RDS Instance"
    Environment = var.environment
    ManagedBy   = "TerraformAI"
  }
}

# --- Outputs ---

output "rds_endpoint" {
  value       = aws_db_instance.postgres.endpoint
  description = "The connection endpoint for the RDS instance"
}

output "rds_identifier" {
  value       = aws_db_instance.postgres.id
  description = "The unique identifier of the RDS instance"
}

output "db_password" {
  value       = random_password.db_password.result
  description = "The randomly generated master password"
  sensitive   = true
}

output "flow_logs_bucket_name" {
  value       = aws_s3_bucket.flow_logs_bucket.id
  description = "The S3 bucket used for VPC flow logs"
}