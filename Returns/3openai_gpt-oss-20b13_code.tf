
#########################
# Provider Configuration
#########################
terraform {
  required_version = ">= 1.3"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

provider "aws" {
  alias  = "uswest3"
  region = "us-west-3"
}

#########################
# Variables
#########################
variable "tags" {
  description = "Default tags to apply to all resources"
  type        = map(string)
  default = {
    Environment = "Production"
    ManagedBy   = "Terraform"
  }
}

#########################
# KMS Key for EFS Encryption
#########################
resource "aws_kms_key" "efs_key" {
  description         = "KMS key for EFS encryption"
  enable_key_rotation = true
  tags                = var.tags
}

#########################
# Data Sources (Source Region)
#########################
data "aws_vpc" "default" {
  default = true
}

data "aws_subnet_ids" "default" {
  vpc_id = data.aws_vpc.default.id
}

#########################
# Security Group (Source Region)
#########################
resource "aws_security_group" "efs_sg" {
  name        = "efs-sg"
  description = "Security group for EFS in us-east-1"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "Allow NFS traffic from VPC"
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }

  egress {
    description = "Restrict egress to VPC CIDR"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }

  tags = var.tags
}

#########################
# EFS File System (Source Region)
#########################
resource "aws_efs_file_system" "main" {
  creation_token   = "my-efs"
  encrypted        = true
  kms_key_id       = aws_kms_key.efs_key.arn
  performance_mode = "generalPurpose"

  backup_policy {
    status = "ENABLED"
  }

  tags = var.tags
}

#########################
# Mount Target (Source Region)
#########################
resource "aws_efs_mount_target" "main" {
  file_system_id  = aws_efs_file_system.main.id
  subnet_id       = element(data.aws_subnet_ids.default.ids, 0)
  security_groups = [aws_security_group.efs_sg.id]
}

#########################
# Data Sources (Replica Region)
#########################
data "aws_vpc" "default_uswest3" {
  provider = aws.uswest3
  default  = true
}

data "aws_subnet_ids" "default_uswest3" {
  provider = aws.uswest3
  vpc_id   = data.aws_vpc.default_uswest3.id
}

#########################
# Security Group (Replica Region)
#########################
resource "aws_security_group" "efs_sg_uswest3" {
  provider = aws.uswest3

  name        = "efs-sg-uswest3"
  description = "Security group for EFS replica in us-west-3"
  vpc_id      = data.aws_vpc.default_uswest3.id

  ingress {
    description = "Allow NFS traffic from VPC"
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.default_uswest3.cidr_block]
  }

  egress {
    description = "Restrict egress to VPC CIDR"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [data.aws_vpc.default_uswest3.cidr_block]
  }

  tags = var.tags
}

#########################
# Replication Configuration
#########################
resource "aws_efs_replication_configuration" "replica" {
  provider = aws.uswest3

  source_file_system_id = aws_efs_file_system.main.id
  destination_region    = "us-west-3"

  tags = var.tags
}

#########################
# Mount Target (Replica Region)
#########################
resource "aws_efs_mount_target" "replica" {
  provider = aws.uswest3

  file_system_id  = aws_efs_replication_configuration.replica.destination_file_system_id
  subnet_id       = element(data.aws_subnet_ids.default_uswest3.ids, 0)
  security_groups = [aws_security_group.efs_sg_uswest3.id]
}

#########################
# AWS Access Analyzer (Account Level)
#########################
resource "aws_accessanalyzer_analyzer" "default" {
  name = "default-analyzer"
  type = "ACCOUNT"
  tags = var.tags
}