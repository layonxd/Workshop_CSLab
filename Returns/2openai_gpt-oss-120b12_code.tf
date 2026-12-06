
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

#########################
# Variables (with defaults) #
#########################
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

variable "instance_class" {
  description = "RDS instance class."
  type        = string
  default     = "db.t3.micro"
}

variable "allocated_storage" {
  description = "Allocated storage (GiB) for the MySQL instance."
  type        = number
  default     = 20
}

variable "backup_retention_days" {
  description = "Number of days to retain automated backups."
  type        = number
  default     = 7
}

#########################
# Random ID & Password  #
#########################
resource "random_id" "db_identifier" {
  byte_length = 4
}

resource "random_password" "master_password" {
  length           = 16
  override_characters = "!@#$%&*()-_=+[]{}<>?"
  special          = true
  upper            = true
  lower            = true
  number           = true
}

#########################
# VPC & Subnet Group    #
#########################
data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }

  # Prefer private subnets if they exist; otherwise fall back to any default subnets
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

resource "aws_db_subnet_group" "default" {
  name       = "mysql-subnet-group-${random_id.db_identifier.hex}"
  subnet_ids = data.aws_subnets.default.ids

  tags = {
    Name        = "mysql-subnet-group-${random_id.db_identifier.hex}"
    Environment = "dev"
  }
}

#########################
# Security Group        #
#########################
resource "aws_security_group" "mysql_sg" {
  name        = "mysql-sg-${random_id.db_identifier.hex}"
  description = "Allow MySQL traffic from within the VPC only"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "MySQL from VPC CIDR"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "mysql-sg-${random_id.db_identifier.hex}"
    Environment = "dev"
  }
}

#########################
# RDS MySQL Instance    #
#########################
resource "aws_db_instance" "mysql" {
  identifier              = "mysql-${random_id.db_identifier.hex}"
  engine                  = "mysql"
  engine_version          = "8.0"
  instance_class          = var.instance_class
  allocated_storage       = var.allocated_storage
  name                    = var.db_name
  username                = "admin"
  password                = random_password.master_password.result
  db_subnet_group_name    = aws_db_subnet_group.default.name
  vpc_security_group_ids  = [aws_security_group.mysql_sg.id]

  # Security & durability
  storage_encrypted       = true
  backup_retention_period = var.backup_retention_days
  backup_window           = "03:00-04:00"
  maintenance_window      = "Sun:05:00-Sun:06:00"
  multi_az                = false
  publicly_accessible     = false
  auto_minor_version_upgrade = true
  deletion_protection     = false

  # Monitoring & logging (basic CloudWatch metrics)
  monitoring_interval     = 60
  enabled_cloudwatch_logs_exports = ["error", "slowquery", "general"]

  tags = {
    Name        = "mysql-${random_id.db_identifier.hex}"
    Environment = "dev"
    Owner       = "terraform"
  }
}