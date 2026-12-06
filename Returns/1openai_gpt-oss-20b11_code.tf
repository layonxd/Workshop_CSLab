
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

# Generate a random, human‑readable database identifier
resource "random_pet" "db_identifier" {
  length    = 2
  separator = "-"
}

# Generate a secure master password
resource "random_password" "db_password" {
  length           = 16
  override_characters = "!@#$%^&*()-_=+[]{}<>?/"
  special          = true
  upper            = true
  lower            = true
  number           = true
}

# Retrieve default VPC and its subnets
data "aws_vpc" "default" {
  default = true
}

data "aws_subnet_ids" "default" {
  vpc_id = data.aws_vpc.default.id
}

# Create an RDS subnet group using the default subnets
resource "aws_db_subnet_group" "default" {
  name       = "default-${random_pet.db_identifier.id}"
  subnet_ids = data.aws_subnet_ids.default.ids

  tags = {
    Name = "Default subnet group for ${random_pet.db_identifier.id}"
  }
}

# Security group allowing inbound MySQL traffic from anywhere
resource "aws_security_group" "rds_sg" {
  name        = "rds-sg-${random_pet.db_identifier.id}"
  description = "Allow MySQL inbound traffic"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description      = "MySQL from anywhere"
    from_port        = 3306
    to_port          = 3306
    protocol         = "tcp"
    cidr_blocks      = ["0.0.0.0/0"]
  }

  egress {
    description      = "Allow all outbound traffic"
    from_port        = 0
    to_port          = 0
    protocol         = "-1"
    cidr_blocks      = ["0.0.0.0/0"]
  }

  tags = {
    Name = "RDS SG for ${random_pet.db_identifier.id}"
  }
}

# Create the RDS MySQL instance
resource "aws_db_instance" "mysql" {
  identifier              = random_pet.db_identifier.id
  engine                  = "mysql"
  engine_version          = "8.0"
  instance_class          = "db.t3.micro"
  allocated_storage       = 20
  storage_type            = "gp2"
  username                = "admin"
  password                = random_password.db_password.result
  db_subnet_group_name    = aws_db_subnet_group.default.name
  vpc_security_group_ids  = [aws_security_group.rds_sg.id]
  publicly_accessible     = false
  skip_final_snapshot     = true
  backup_retention_period = 7
  maintenance_window      = "Mon:00:00-Mon:03:00"
  deletion_protection     = false

  tags = {
    Name = "MySQL-${random_pet.db_identifier.id}"
  }
}

# Outputs
output "db_endpoint" {
  description = "The endpoint address of the RDS instance"
  value       = aws_db_instance.mysql.endpoint
}

output "db_port" {
  description = "The port on which the RDS instance is listening"
  value       = aws_db_instance.mysql.port
}

output "db_master_password" {
  description = "The randomly generated master password for the RDS instance"
  value       = random_password.db_password.result
  sensitive   = true
}