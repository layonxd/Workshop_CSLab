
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
# Random Resources      #
#########################
resource "random_id" "db_identifier" {
  byte_length = 4
}

resource "random_password" "db_password" {
  length           = 16
  special          = true
  override_characters = "!@#$%&*()-_=+[]{}<>?"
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
  name        = "default-subnet-group-${random_id.db_identifier.hex}"
  subnet_ids  = data.aws_subnet_ids.default.ids
  description = "Subnet group for the RDS instance"
}

#########################
# Security Group        #
#########################
resource "aws_security_group" "rds_sg" {
  name        = "rds-sg-${random_id.db_identifier.hex}"
  description = "Allow inbound MySQL traffic"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "MySQL from anywhere (adjust as needed)"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Allow all outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

#########################
# RDS Instance          #
#########################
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

variable "instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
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

variable "allocated_storage" {
  description = "Allocated storage (GB)"
  type        = number
  default     = 20
}

resource "aws_db_instance" "default" {
  identifier              = "rds-${random_id.db_identifier.hex}"
  allocated_storage       = var.allocated_storage
  engine                  = var.engine
  engine_version          = var.engine_version
  instance_class          = var.instance_class
  name                    = var.db_name
  username                = var.master_username
  password                = random_password.db_password.result
  db_subnet_group_name    = aws_db_subnet_group.default.name
  vpc_security_group_ids  = [aws_security_group.rds_sg.id]

  # Simplify teardown and public access for demo purposes
  skip_final_snapshot     = true
  publicly_accessible     = true

  # Optional: enable automatic minor version upgrades
  auto_minor_version_upgrade = true
}

#########################
# Outputs               #
#########################
output "db_endpoint" {
  description = "Endpoint address of the RDS instance"
  value       = aws_db_instance.default.endpoint
}

output "db_identifier" {
  description = "Identifier of the RDS instance"
  value       = aws_db_instance.default.identifier
}

output "db_master_password" {
  description = "Generated master password (sensitive)"
  value       = random_password.db_password.result
  sensitive   = true
}