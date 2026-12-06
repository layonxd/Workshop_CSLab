
terraform {
  required_version = ">= 1.3"

  required_providers {
    aws   = { source = "hashicorp/aws",   version = "~> 5.0" }
    random = { source = "hashicorp/random", version = "~> 3.0" }
  }
}

#########################
# Variables
#########################
variable "region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "engine_version" {
  description = "MySQL engine version"
  type        = string
  default     = "8.0.32"
}

variable "allocated_storage" {
  description = "Allocated storage in GB"
  type        = number
  default     = 20
}

variable "backup_retention" {
  description = "Backup retention period in days"
  type        = number
  default     = 7
}

variable "monitoring_interval" {
  description = "Enhanced monitoring interval in seconds"
  type        = number
  default     = 60
}

variable "publicly_accessible" {
  description = "Whether the DB instance is publicly accessible"
  type        = bool
  default     = false
}

variable "deletion_protection" {
  description = "Enable deletion protection"
  type        = bool
  default     = false
}

#########################
# Provider
#########################
provider "aws" {
  region = var.region
}

#########################
# Random resources
#########################
resource "random_id" "db_id" {
  byte_length = 4
}

resource "random_password" "master_pwd" {
  length           = 16
  special          = true
  override_special = "_-"
}

resource "random_id" "subnet_group" {
  byte_length = 4
}

resource "random_id" "security_group" {
  byte_length = 4
}

resource "random_id" "db_name" {
  byte_length = 4
}

resource "random_id" "snapshot" {
  byte_length = 4
}

#########################
# Data sources
#########################
data "aws_vpc" "default" {
  default = true
}

data "aws_subnet_ids" "default" {
  vpc_id = data.aws_vpc.default.id
}

#########################
# Subnet group
#########################
resource "aws_db_subnet_group" "default" {
  name       = "subnet-group-${random_id.subnet_group.hex}"
  subnet_ids = data.aws_subnet_ids.default.ids

  tags = merge(
    var.tags,
    {
      Name = "subnet-group-${random_id.subnet_group.hex}"
    }
  )
}

#########################
# Security group
#########################
resource "aws_security_group" "rds_sg" {
  name        = "sg-${random_id.security_group.hex}"
  description = "Security group for RDS MySQL instance"
  vpc_id      = data.aws_vpc.default.id

  # No inbound rules – instance is not publicly accessible unless explicitly enabled
  dynamic "ingress" {
    for_each = var.publicly_accessible ? [1] : []
    content {
      description = "Allow inbound MySQL traffic from anywhere"
      from_port   = 3306
      to_port     = 3306
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  egress {
    description = "Allow all outbound traffic within the VPC"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }

  tags = merge(
    var.tags,
    {
      Name = "sg-${random_id.security_group.hex}"
    }
  )
}

#########################
# RDS instance
#########################
resource "aws_db_instance" "mysql" {
  identifier              = "db-${random_id.db_id.hex}"
  allocated_storage       = var.allocated_storage
  storage_type            = "gp2"
  engine                  = "mysql"
  engine_version          = var.engine_version
  instance_class          = var.instance_class
  name                    = "db${random_id.db_name.hex}"
  username                = "admin"
  password                = random_password.master_pwd.result
  db_subnet_group_name    = aws_db_subnet_group.default.name
  vpc_security_group_ids  = [aws_security_group.rds_sg.id]
  publicly_accessible     = var.publicly_accessible
  deletion_protection     = var.deletion_protection
  backup_retention_period = var.backup_retention
  monitoring_interval     = var.monitoring_interval
  storage_encrypted       = true
  iam_database_authentication_enabled = true
  skip_final_snapshot     = false
  final_snapshot_identifier = "final-snap-${random_id.snapshot.hex}"
  multi_az                = false

  tags = merge(
    var.tags,
    {
      Name = "db-${random_id.db_id.hex}"
    }
  )
}

#########################
# Outputs
#########################
output "db_endpoint" {
  description = "Endpoint address of the RDS instance"
  value       = aws_db_instance.mysql.endpoint
}

output "db_port" {
  description = "Port number of the RDS instance"
  value       = aws_db_instance.mysql.port
}

output "master_username" {
  description = "Master username"
  value       = aws_db_instance.mysql.username
}

output "master_password" {
  description = "Master password (sensitive)"
  value       = random_password.master_pwd.result
  sensitive   = true
}