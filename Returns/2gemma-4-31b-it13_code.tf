
# Provider Configuration
terraform {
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

# Variables
variable "aws_region" {
  description = "AWS region to deploy resources"
  type        = string
  default     = "us-east-1"
}

variable "db_instance_class" {
  description = "The instance type of the RDS instance"
  type        = string
  default     = "db.t3.micro"
}

variable "db_allocated_storage" {
  description = "The allocated storage in gigabytes"
  type        = number
  default     = 20
}

variable "db_engine_version" {
  description = "MySQL engine version"
  type        = string
  default     = "8.0"
}

# Randomly generate DB identifier and password
resource "random_id" "db_id" {
  byte_length = 4
}

resource "random_password" "db_password" {
  length           = 16
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

# Network Infrastructure
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name    = "mysql-vpc"
    Project = "TerraformAI-MySQL"
  }
}

resource "aws_subnet" "private_1" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.1.0/24"
  availability_zone = "${var.aws_region}a"

  tags = {
    Name    = "mysql-private-1"
    Project = "TerraformAI-MySQL"
  }
}

resource "aws_subnet" "private_2" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.2.0/24"
  availability_zone = "${var.aws_region}b"

  tags = {
    Name    = "mysql-private-2"
    Project = "TerraformAI-MySQL"
  }
}

resource "aws_db_subnet_group" "mysql_subnet_group" {
  name       = "mysql-subnet-group"
  subnet_ids = [aws_subnet.private_1.id, aws_subnet.private_2.id]

  tags = {
    Name    = "mysql-subnet-group"
    Project = "TerraformAI-MySQL"
  }
}

# VPC Flow Logs for Observability
resource "aws_cloudwatch_log_group" "flow_log_group" {
  name              = "/aws/vpc-flow-logs/mysql-vpc"
  retention_in_days = 7

  tags = {
    Project = "TerraformAI-MySQL"
  }
}

resource "aws_iam_role" "flow_log_role" {
  name = "mysql-vpc-flow-log-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "vpc-flow-logs.amazonaws.com"
        }
      },
    ]
  })

  tags = {
    Project = "TerraformAI-MySQL"
  }
}

resource "aws_iam_role_policy" "flow_log_policy" {
  name = "mysql-vpc-flow-log-policy"
  role = aws_iam_role.flow_log_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents",
          "logs:DescribeLogGroups",
          "logs:DescribeLogStreams",
        ]
        Effect   = "Allow"
        Resource = "*"
      },
    ]
  })
}

resource "aws_flow_log" "main" {
  iam_role_arn    = aws_iam_role.flow_log_role.arn
  log_destination = aws_cloudwatch_log_group.flow_log_group.arn
  traffic_type    = "ALL"
  vpc_id          = aws_vpc.main.id

  tags = {
    Name    = "mysql-vpc-flow-log"
    Project = "TerraformAI-MySQL"
  }
}

# Security Group: Restrict access to MySQL port (3306)
resource "aws_security_group" "mysql_sg" {
  name        = "mysql-security-group"
  description = "Allow MySQL traffic from within VPC"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "Allow MySQL inbound traffic from within the VPC CIDR"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = [aws_vpc.main.cidr_block]
  }

  egress {
    description = "Allow outbound traffic only to the VPC CIDR for internal communication"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [aws_vpc.main.cidr_block]
  }

  tags = {
    Name    = "mysql-sg"
    Project = "TerraformAI-MySQL"
  }
}

# MySQL Database Instance
resource "aws_db_instance" "mysql_db" {
  identifier           = "mysql-${random_id.db_id.hex}"
  engine               = "mysql"
  engine_version       = var.db_engine_version
  instance_class       = var.db_instance_class
  allocated_storage    = var.db_allocated_storage
  storage_type         = "gp2"
  
  # Credentials
  username             = "admin"
  password             = random_password.db_password.result

  # Network & Security
  db_subnet_group_name   = aws_db_subnet_group.mysql_subnet_group.name
  vpc_security_group_ids = [aws_security_group.mysql_sg.id]
  publicly_accessible    = false
  storage_encrypted      = true
  
  # IAM Database Authentication
  iam_database_authentication_enabled = true

  # Backup and Maintenance
  backup_retention_period = 7
  skip_final_snapshot     = true
  deletion_protection     = false

  # Logging
  enabled_cloudwatch_logs_exports = ["error", "general", "slowquery"]

  tags = {
    Name    = "mysql-instance"
    Project = "TerraformAI-MySQL"
  }
}

# Outputs
output "db_instance_endpoint" {
  description = "The connection endpoint for the RDS instance"
  value       = aws_db_instance.mysql_db.endpoint
}

output "db_instance_identifier" {
  description = "The identifier of the RDS instance"
  value       = aws_db_instance.mysql_db.identifier
}

output "db_password" {
  description = "The randomly generated password for the database"
  value       = random_password.db_password.result
  sensitive   = true
}