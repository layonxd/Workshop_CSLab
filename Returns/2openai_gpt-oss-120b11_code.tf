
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
# Variables             #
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

variable "db_username" {
  description = "Master username for the MySQL instance."
  type        = string
  default     = "admin"
}

#########################
# Random Resources      #
#########################
resource "random_id" "db_suffix" {
  byte_length = 4
}

resource "random_password" "db_password" {
  length           = 16
  special          = true
  override_characters = "!@#$%&*()-_=+[]{}<>?"
}

#########################
# Networking Resources  #
#########################
data "aws_vpc" "default" {
  default = true
}

data "aws_subnet_ids" "default" {
  vpc_id = data.aws_vpc.default.id
}

resource "aws_db_subnet_group" "default" {
  name       = "mysql-subnet-group-${random_id.db_suffix.hex}"
  subnet_ids = data.aws_subnet_ids.default.ids
  description = "Subnet group for the MySQL RDS instance."
}

resource "aws_security_group" "mysql_sg" {
  name        = "mysql-sg-${random_id.db_suffix.hex}"
  description = "Allow inbound MySQL traffic"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "MySQL from anywhere"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "mysql-sg-${random_id.db_suffix.hex}"
  }
}

#########################
# RDS MySQL Instance    #
#########################
resource "aws_db_instance" "mysql" {
  identifier              = "mysql-${random_id.db_suffix.hex}"
  engine                  = "mysql"
  engine_version          = "8.0"
  instance_class          = "db.t3.micro"
  allocated_storage       = 20
  storage_type            = "gp2"
  name                    = var.db_name
  username                = var.db_username
  password                = random_password.db_password.result
  db_subnet_group_name    = aws_db_subnet_group.default.name
  vpc_security_group_ids  = [aws_security_group.mysql_sg.id]
  skip_final_snapshot     = true
  publicly_accessible     = true
  deletion_protection     = false
  backup_retention_period = 7

  tags = {
    Name = "mysql-${random_id.db_suffix.hex}"
  }
}

#########################
# Outputs               #
#########################
output "db_endpoint" {
  description = "Endpoint address of the MySQL instance."
  value       = aws_db_instance.mysql.endpoint
}

output "db_username" {
  description = "Master username for the MySQL instance."
  value       = var.db_username
}

output "db_password" {
  description = "Generated master password for the MySQL instance."
  value       = random_password.db_password.result
  sensitive   = true
}