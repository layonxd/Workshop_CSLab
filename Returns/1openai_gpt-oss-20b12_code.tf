
#########################
# Provider Configuration
#########################
provider "aws" {
  region = var.aws_region
}

provider "random" {}

#########################
# Data Sources
#########################
data "aws_availability_zones" "available" {
  state = "available"
}

#########################
# Random Resources
#########################
resource "random_id" "db_identifier" {
  byte_length = 4
}

resource "random_password" "master_password" {
  length           = 16
  special          = true
  override_characters = ""
}

#########################
# VPC and Networking
#########################
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(var.tags, {
    Name = "main-vpc"
  })
}

resource "aws_subnet" "subnet" {
  count                   = length(var.subnet_cidrs)
  cidr_block              = var.subnet_cidrs[count.index]
  vpc_id                  = aws_vpc.main.id
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = false

  tags = merge(var.tags, {
    Name = "subnet-${count.index}"
  })
}

resource "aws_db_subnet_group" "rds_subnet_group" {
  name       = "rds-subnet-group-${random_id.db_identifier.hex}"
  subnet_ids = aws_subnet.subnet[*].id

  tags = merge(var.tags, {
    Name = "rds-subnet-group"
  })
}

resource "aws_security_group" "rds_sg" {
  name        = "rds-sg-${random_id.db_identifier.hex}"
  description = "Security group for RDS instance"
  vpc_id      = aws_vpc.main.id

  ingress = [
    {
      from_port   = 5432
      to_port     = 5432
      protocol    = "tcp"
      cidr_blocks = [var.allowed_cidr]
    }
  ]

  egress = [
    {
      from_port   = 0
      to_port     = 0
      protocol    = "-1"
      cidr_blocks = ["0.0.0.0/0"]
    }
  ]

  tags = merge(var.tags, {
    Name = "rds-sg"
  })
}

#########################
# RDS Instance
#########################
locals {
  major_version = split(".", var.engine_version)[0]
}

resource "aws_db_instance" "postgres" {
  identifier              = "rds-${random_id.db_identifier.hex}"
  engine                  = var.engine
  engine_version          = var.engine_version
  instance_class          = var.db_instance_class
  allocated_storage       = var.allocated_storage
  name                    = var.db_name
  username                = var.master_username
  password                = random_password.master_password.result
  parameter_group_name    = "default.${var.engine}${local.major_version}"
  db_subnet_group_name    = aws_db_subnet_group.rds_subnet_group.name
  vpc_security_group_ids = [aws_security_group.rds_sg.id]

  publicly_accessible   = false
  storage_encrypted     = true
  backup_retention_period = 7
  deletion_protection   = false
  enabled_log_types     = ["postgresql"]

  tags = merge(var.tags, {
    Name = "postgres-rds"
  })
}

#########################
# Outputs
#########################
output "db_endpoint" {
  description = "Endpoint address of the RDS instance"
  value       = aws_db_instance.postgres.endpoint
}

output "db_port" {
  description = "Port of the RDS instance"
  value       = aws_db_instance.postgres.port
}

output "db_identifier" {
  description = "Identifier of the RDS instance"
  value       = aws_db_instance.postgres.id
}

#########################
# Variables
#########################
variable "aws_region" {
  description = "AWS region to deploy resources"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "dev"
}

variable "allowed_cidr" {
  description = "CIDR block allowed to access the RDS instance"
  type        = string
  default     = "0.0.0.0/0"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "subnet_cidrs" {
  description = "CIDR blocks for subnets"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "db_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "allocated_storage" {
  description = "Allocated storage in GB"
  type        = number
  default     = 20
}

variable "engine_version" {
  description = "Database engine version"
  type        = string
  default     = "13.3"
}

variable "engine" {
  description = "Database engine"
  type        = string
  default     = "postgres"
}

variable "db_name" {
  description = "Database name"
  type        = string
  default     = "mydb"
}

variable "master_username" {
  description = "Master username"
  type        = string
  default     = "admin"
}

variable "tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
  default     = {
    Terraform = "true"
  }
}