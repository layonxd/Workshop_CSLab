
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

  # Pin zone identity to avoid supply‑chain issues
  filter {
    name   = "region-name"
    values = [var.aws_region]
  }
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
# IAM Role for Flow Logs
#########################
resource "aws_iam_role" "flow_log_role" {
  name = "flow-log-role-${random_id.db_identifier.hex}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "vpc-flow-logs.amazonaws.com"
        }
      }
    ]
  })

  tags = merge(var.tags, {
    Name = "flow-log-role"
  })
}

resource "aws_iam_policy" "flow_log_policy" {
  name   = "flow-log-policy-${random_id.db_identifier.hex}"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents",
          "logs:DescribeLogGroups",
          "logs:DescribeLogStreams"
        ]
        Effect   = "Allow"
        Resource = "*"
      }
    ]
  })

  tags = merge(var.tags, {
    Name = "flow-log-policy"
  })
}

resource "aws_iam_role_policy_attachment" "flow_log_role_attachment" {
  role       = aws_iam_role.flow_log_role.name
  policy_arn = aws_iam_policy.flow_log_policy.arn
}

#########################
# CloudWatch Log Group for Flow Logs
#########################
resource "aws_cloudwatch_log_group" "flow_log_group" {
  name              = "/aws/vpc/flow-logs-${random_id.db_identifier.hex}"
  retention_in_days = var.flow_log_retention_days

  tags = merge(var.tags, {
    Name = "flow-log-group"
  })
}

#########################
# VPC Flow Log
#########################
resource "aws_flow_log" "flow_log" {
  log_destination      = aws_cloudwatch_log_group.flow_log_group.arn
  log_destination_type = "cloud-watch-logs"
  resource_id          = aws_vpc.main.id
  traffic_type         = "ALL"
  iam_role_arn         = aws_iam_role.flow_log_role.arn

  tags = merge(var.tags, {
    Name = "flow-log"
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
  deletion_protection   = true
  iam_database_authentication_enabled = true
  enabled_cloudwatch_logs_exports = ["postgresql"]
  monitoring_interval = 60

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

variable "flow_log_retention_days" {
  description = "Retention period for VPC Flow Log CloudWatch Log Group (days)"
  type        = number
  default     = 30
}