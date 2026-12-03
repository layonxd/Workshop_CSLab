
#########################
# Provider Configuration #
#########################
variable "region" {
  description = "AWS region to deploy resources"
  type        = string
  default     = "us-east-1"
}

provider "aws" {
  region = var.region
}

#########################
# Random Identifiers    #
#########################
resource "random_id" "db_identifier" {
  byte_length = 4
}

resource "random_password" "master_password" {
  length           = 16
  special          = true
  override_characters = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
}

#########################
# VPC & Subnet Data     #
#########################
data "aws_vpc" "default" {
  default = true
}

data "aws_subnet_ids" "default" {
  vpc_id = data.aws_vpc.default.id
}

#########################
# DB Subnet Group       #
#########################
resource "aws_db_subnet_group" "default" {
  name        = "rds-subnet-${random_id.db_identifier.hex}"
  subnet_ids  = data.aws_subnet_ids.default.ids
  description = "Subnet group for the RDS instance"
}

#########################
# Security Group        #
#########################
resource "aws_security_group" "rds_sg" {
  name        = "rds-sg-${random_id.db_identifier.hex}"
  description = "Allow inbound MySQL traffic to RDS"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "MySQL/Aurora"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]   # Adjust to tighter CIDR as needed
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

#########################
# RDS Instance          #
#########################
variable "allocated_storage" {
  description = "Allocated storage (GB) for the DB"
  type        = number
  default     = 20
}

variable "engine" {
  description = "Database engine"
  type        = string
  default     = "mysql"
}

variable "engine_version" {
  description = "Engine version"
  type        = string
  default     = "8.0"
}

variable "instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "db_name" {
  description = "Initial database name"
  type        = string
  default     = "mydb"
}

variable "master_username" {
  description = "Master username for the DB"
  type        = string
  default     = "admin"
}

resource "aws_db_instance" "default" {
  identifier              = "rds-${random_id.db_identifier.hex}"
  allocated_storage       = var.allocated_storage
  engine                  = var.engine
  engine_version          = var.engine_version
  instance_class          = var.instance_class
  name                    = var.db_name
  username                = var.master_username
  password                = random_password.master_password.result
  db_subnet_group_name    = aws_db_subnet_group.default.name
  vpc_security_group_ids  = [aws_security_group.rds_sg.id]

  publicly_accessible     = true
  skip_final_snapshot     = true
  storage_type            = "gp2"
  backup_retention_period = 7
  multi_az                = false
  apply_immediately       = true
}

#########################
# Outputs               #
#########################
output "rds_endpoint" {
  description = "Endpoint address of the RDS instance"
  value       = aws_db_instance.default.endpoint
}

output "rds_port" {
  description = "Port of the RDS instance"
  value       = aws_db_instance.default.port
}

output "rds_master_password" {
  description = "Generated master password for the RDS instance"
  value       = random_password.master_password.result
  sensitive   = true
}