
# ──────────────────────────────────────────────
# Provider
# ──────────────────────────────────────────────
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = var.common_tags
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
  description = "Prefix used for naming and tagging"
  type        = string
  default     = "mysql-20gb"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.42.0.0/16"
}

variable "subnet_cidr_a" {
  description = "CIDR for subnet in AZ-a"
  type        = string
  default     = "10.42.1.0/24"
}

variable "subnet_cidr_b" {
  description = "CIDR for subnet in AZ-b"
  type        = string
  default     = "10.42.2.0/24"
}

variable "db_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "db_engine_version" {
  description = "MySQL engine version"
  type        = string
  default     = "8.0"
}

variable "db_name" {
  description = "Initial database name"
  type        = string
  default     = "appdb"
}

variable "db_username" {
  description = "Master username for the RDS instance"
  type        = string
  default     = "admin"
}

variable "allocated_storage_gb" {
  description = "Storage size in GB"
  type        = number
  default     = 20
}

variable "backup_retention_days" {
  description = "Automated backup retention in days"
  type        = number
  default     = 7
}

variable "common_tags" {
  description = "Tags applied to every resource"
  type        = map(string)
  default = {
    Project     = "mysql-20gb"
    Environment = "production"
    ManagedBy   = "terraform"
  }
}

# ──────────────────────────────────────────────
# Random ID & Password
# ──────────────────────────────────────────────
resource "random_string" "db_id_suffix" {
  length  = 8
  special = false
  upper   = false
  lower   = true
  number  = true
}

resource "random_password" "db_password" {
  length           = 20
  special          = true
  upper            = true
  lower            = true
  number           = true
  override_special = "!#$%&*()-_=+[]{}:;<>,.?/"
}

# ──────────────────────────────────────────────
# VPC & Subnets
# ──────────────────────────────────────────────
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}

resource "aws_subnet" "a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.subnet_cidr_a
  availability_zone = "${var.aws_region}a"

  tags = {
    Name = "${var.project_name}-subnet-a"
  }
}

resource "aws_subnet" "b" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.subnet_cidr_b
  availability_zone = "${var.aws_region}b"

  tags = {
    Name = "${var.project_name}-subnet-b"
  }
}

# ──────────────────────────────────────────────
# Security Group – MySQL only, VPC-internal
# ──────────────────────────────────────────────
resource "aws_security_group" "rds" {
  name        = "${var.project_name}-rds-sg"
  description = "Allow MySQL traffic from within the VPC only"
  vpc_id      = aws_vpc.main.id

  # MySQL from VPC CIDR only
  ingress {
    description = "MySQL from VPC"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  # Restrict egress to VPC CIDR only (secure-by-default)
  egress {
    description = "Allow outbound to VPC only"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [var.vpc_cidr]
  }

  tags = {
    Name = "${var.project_name}-rds-sg"
  }
}

# ──────────────────────────────────────────────
# RDS Subnet Group
# ──────────────────────────────────────────────
resource "aws_db_subnet_group" "main" {
  name       = "${var.project_name}-subnet-group"
  subnet_ids = [aws_subnet.a.id, aws_subnet.b.id]

  tags = {
    Name = "${var.project_name}-subnet-group"
  }
}

# ──────────────────────────────────────────────
# RDS MySQL Instance
# ──────────────────────────────────────────────
resource "aws_db_instance" "mysql" {
  identifier     = "${var.project_name}-${random_string.db_id_suffix.result}"
  engine         = "mysql"
  engine_version = var.db_engine_version
  instance_class = var.db_instance_class

  allocated_storage     = var.allocated_storage_gb
  storage_type          = "gp3"
  storage_encrypted     = true
  iops                  = 300
  throughput            = 125

  db_name  = var.db_name
  username = var.db_username
  password = random_password.db_password.result

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]

  publicly_accessible = false
  multi_az            = false

  backup_retention_period    = var.backup_retention_days
  deletion_protection        = true
  skip_final_snapshot        = false
  final_snapshot_identifier  = "${var.project_name}-final-${random_string.db_id_suffix.result}"

  auto_minor_version_upgrade = true
  apply_immediately          = false

  # Enable IAM database authentication
  iam_database_authentication_enabled = true

  # Enable CloudWatch log export for observability
  cloudwatch_logs_export_configuration = ["error", "slowquery"]

  performance_insights_enabled          = true
  performance_insights_retention_period = 7

  monitoring_interval = 0 # 0 disables enhanced monitoring (cost saving)

  tags = {
    Name = "${var.project_name}-${random_string.db_id_suffix.result}"
  }
}

# ──────────────────────────────────────────────
# Store password in SSM Parameter Store (encrypted)
# ──────────────────────────────────────────────
resource "aws_ssm_parameter" "db_password" {
  name  = "/${var.project_name}/db-password"
  type  = "SecureString"
  value = random_password.db_password.result

  tags = {
    Name = "${var.project_name}-db-password"
  }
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
  value       = var.db_username
}

output "db_password_ssm_path" {
  description = "SSM Parameter Store path where the password is stored"
  value       = aws_ssm_parameter.db_password.name
}

output "db_security_group_id" {
  description = "Security Group ID attached to RDS"
  value       = aws_security_group.rds.id
}