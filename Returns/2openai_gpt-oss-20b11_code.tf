
terraform {
  required_version = ">= 1.0"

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

# Discover the default VPC and its subnets
data "aws_vpc" "default" {
  default = true
}

data "aws_subnet_ids" "default" {
  vpc_id = data.aws_vpc.default.id
}

# Random resources for instance ID, DB username, and password
resource "random_id" "db_instance_id" {
  byte_length = 4
}

resource "random_string" "db_username" {
  length  = 8
  special = false
  upper   = false
  lower   = true
  numeric = true
}

resource "random_password" "db_password" {
  length           = 16
  special          = true
  override_characters = "!@#$%^&*()-_=+[]{}<>?"
}

# Subnet group for the RDS instance
resource "aws_db_subnet_group" "default" {
  name       = "default-${random_id.db_instance_id.hex}"
  subnet_ids = data.aws_subnet_ids.default.ids

  tags = {
    Name = "default-${random_id.db_instance_id.hex}"
  }
}

# Security group allowing MySQL access
resource "aws_security_group" "mysql_sg" {
  name        = "mysql-sg-${random_id.db_instance_id.hex}"
  description = "Allow MySQL inbound"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "mysql-sg-${random_id.db_instance_id.hex}"
  }
}

# RDS MySQL instance
resource "aws_db_instance" "mysql" {
  identifier              = random_id.db_instance_id.hex
  allocated_storage       = 20
  storage_type            = "gp2"
  engine                  = "mysql"
  engine_version          = "8.0"
  instance_class          = "db.t3.micro"
  name                    = "mydb"
  username                = random_string.db_username.result
  password                = random_password.db_password.result
  db_subnet_group_name    = aws_db_subnet_group.default.name
  vpc_security_group_ids  = [aws_security_group.mysql_sg.id]
  publicly_accessible     = true
  skip_final_snapshot     = true
  backup_retention_period = 7
  deletion_protection     = false

  tags = {
    Name = "mysql-${random_id.db_instance_id.hex}"
  }
}

# Outputs
output "db_endpoint" {
  description = "Endpoint address of the RDS instance"
  value       = aws_db_instance.mysql.endpoint
}

output "db_username" {
  description = "Username for the MySQL database"
  value       = random_string.db_username.result
}

output "db_password" {
  description = "Password for the MySQL database"
  value       = random_password.db_password.result
  sensitive   = true
}