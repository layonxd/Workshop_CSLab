
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 4.50"
    }
  }
}

provider "aws" {
  region = var.source_region

  default_tags {
    tags = {
      Project     = "efs-replication"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

# ---------------------------------------------------------------------------
# Variables
# ---------------------------------------------------------------------------

variable "source_region" {
  description = "AWS region for the source EFS file system"
  type        = string
  default     = "us-west-2"
}

variable "destination_region" {
  description = "AWS region for the EFS replica"
  type        = string
  default     = "us-west-3"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "subnet_cidr_a" {
  description = "CIDR block for subnet in AZ-a"
  type        = string
  default     = "10.0.1.0/24"
}

variable "subnet_cidr_b" {
  description = "CIDR block for subnet in AZ-b"
  type        = string
  default     = "10.0.2.0/24"
}

variable "environment" {
  description = "Deployment environment name"
  type        = string
  default     = "production"
}

# ---------------------------------------------------------------------------
# Networking
# ---------------------------------------------------------------------------

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "efs-replication-vpc"
  }
}

resource "aws_subnet" "a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.subnet_cidr_a
  availability_zone = "${var.source_region}a"

  tags = {
    Name = "efs-subnet-a"
  }
}

resource "aws_subnet" "b" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.subnet_cidr_b
  availability_zone = "${var.source_region}b"

  tags = {
    Name = "efs-subnet-b"
  }
}

# ---------------------------------------------------------------------------
# Security Group – restrict NFS to VPC-internal traffic only
# ---------------------------------------------------------------------------

resource "aws_security_group" "efs" {
  name        = "sg-efs-${var.environment}"
  description = "Allow NFS (2049) from within the VPC only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "NFS from VPC"
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "Allow all outbound (required for EFS data plane)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "sg-efs-${var.environment}"
  }
}

# ---------------------------------------------------------------------------
# KMS Key – encryption at rest with automatic rotation
# ---------------------------------------------------------------------------

resource "aws_kms_key" "efs" {
  description             = "KMS key for EFS at-rest encryption"
  deletion_window_in_days = 30
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowRootAccount"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "AllowEFSService"
        Effect = "Allow"
        Principal = {
          Service = "elasticfilesystem.amazonaws.com"
        }
        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:DescribeKey"
        ]
        Resource = "*"
      }
    ]
  })

  tags = {
    Name = "kms-efs-${var.environment}"
  }
}

data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# EFS File System (Source)
# ---------------------------------------------------------------------------

resource "aws_efs_file_system" "source" {
  creation_token      = "efs-source-${var.environment}"
  encrypted           = true
  kms_key_id          = aws_kms_key.efs.arn
  performance_mode    = "generalPurpose"
  throughput_mode     = "bursting"
  encryption_in_transit = true

  tags = {
    Name = "efs-source-${var.environment}"
  }
}

# ---------------------------------------------------------------------------
# Mount Targets (one per AZ for HA)
# ---------------------------------------------------------------------------

resource "aws_efs_mount_target" "a" {
  file_system_id  = aws_efs_file_system.source.id
  subnet_id       = aws_subnet.a.id
  security_groups = [aws_security_group.efs.id]
}

resource "aws_efs_mount_target" "b" {
  file_system_id  = aws_efs_file_system.source.id
  subnet_id       = aws_subnet.b.id
  security_groups = [aws_security_group.efs.id]
}

# ---------------------------------------------------------------------------
# EFS Cross-Region Replication → us-west-3
# ---------------------------------------------------------------------------

resource "aws_efs_replication_configuration" "to_us_west_3" {
  file_system_id     = aws_efs_file_system.source.id
  destination_region = var.destination_region
}

# ---------------------------------------------------------------------------
# Outputs
# ---------------------------------------------------------------------------

output "source_efs_id" {
  description = "File system ID of the source EFS"
  value       = aws_efs_file_system.source.id
}

output "source_efs_dns_name" {
  description = "DNS name of the source EFS"
  value       = aws_efs_file_system.source.dns_name
}

output "destination_region" {
  description = "Region where the replica resides"
  value       = var.destination_region
}

output "kms_key_arn" {
  description = "ARN of the KMS key used for encryption"
  value       = aws_kms_key.efs.arn
}