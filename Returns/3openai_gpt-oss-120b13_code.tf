
#########################
# Provider Configuration #
#########################
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

# Primary region (where the source EFS lives)
provider "aws" {
  region = var.primary_region
}

#################
# Input Variables #
#################
variable "primary_region" {
  description = "AWS region where the primary EFS will be created."
  type        = string
  default     = "us-east-1"
}

variable "replica_region" {
  description = "AWS region where the EFS replica will be created."
  type        = string
  default     = "us-west-3"
}

variable "efs_name" {
  description = "Name tag for the EFS file system."
  type        = string
  default     = "example-efs"
}

variable "tags" {
  description = "Common tags to apply to all resources."
  type        = map(string)
  default = {
    Environment = "dev"
    Owner       = "terraform-ai"
    ManagedBy   = "Terraform"
  }
}

#########################
# Data Sources (VPC)    #
#########################
data "aws_vpc" "default" {
  default = true
}

data "aws_subnet_ids" "default" {
  vpc_id = data.aws_vpc.default.id
}

#########################
# KMS Key for EFS Encryption #
#########################
resource "aws_kms_key" "efs" {
  description         = "KMS key for encrypting EFS ${var.efs_name}"
  enable_key_rotation = true

  tags = merge(var.tags, {
    Name = "${var.efs_name}-kms"
  })
}

#########################
# Security Group for EFS #
#########################
resource "aws_security_group" "efs_sg" {
  name        = "${var.efs_name}-sg"
  description = "Security group for EFS mount targets"
  vpc_id      = data.aws_vpc.default.id

  # Allow NFS (port 2049) from within the VPC only
  ingress {
    description = "Allow NFS from VPC CIDR"
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }

  # Restrict egress to the VPC CIDR (least‑privilege)
  egress {
    description = "Allow outbound to VPC only"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }

  tags = merge(var.tags, {
    Name = "${var.efs_name}-sg"
  })
}

#########################
# Primary EFS File System #
#########################
resource "aws_efs_file_system" "primary" {
  creation_token   = var.efs_name
  encrypted        = true
  kms_key_id       = aws_kms_key.efs.arn
  performance_mode = "generalPurpose"

  lifecycle_policy {
    transition_to_ia = "AFTER_30_DAYS"
  }

  backup_policy {
    status = "ENABLED"
  }

  tags = merge(var.tags, {
    Name = var.efs_name
  })
}

# Mount targets – one per subnet (i.e., per AZ)
resource "aws_efs_mount_target" "primary" {
  for_each       = toset(data.aws_subnet_ids.default.ids)
  file_system_id = aws_efs_file_system.primary.id
  subnet_id      = each.value
  security_groups = [aws_security_group.efs_sg.id]
}

#########################
# IAM Role for Replication #
#########################
resource "aws_iam_role" "efs_replication_role" {
  name = "${var.efs_name}-replication-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "elasticfilesystem.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })

  tags = merge(var.tags, {
    Name = "${var.efs_name}-replication-role"
  })
}

resource "aws_iam_policy" "efs_replication_policy" {
  name        = "${var.efs_name}-replication-policy"
  description = "Policy granting EFS permission to replicate data."

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = [
          "elasticfilesystem:CreateReplicationConfiguration",
          "elasticfilesystem:DeleteReplicationConfiguration",
          "elasticfilesystem:DescribeReplicationConfigurations",
          "elasticfilesystem:UpdateReplicationConfiguration"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "efs_replication_attach" {
  role       = aws_iam_role.efs_replication_role.name
  policy_arn = aws_iam_policy.efs_replication_policy.arn
}

#########################
# EFS Replication Config #
#########################
resource "aws_efs_replication_configuration" "replica" {
  source_file_system_id = aws_efs_file_system.primary.id
  destination_region    = var.replica_region

  replication_configuration {
    destination {
      region = var.replica_region
    }

    # Use the same KMS key for the replica (optional – can be omitted to use the default AWS‑managed key)
    kms_key_id = aws_kms_key.efs.arn

    role_arn = aws_iam_role.efs_replication_role.arn
  }

  tags = merge(var.tags, {
    Name = "${var.efs_name}-replica"
  })
}

#########################
# IAM Access Analyzer   #
#########################
resource "aws_access_analyzer_analyzer" "default" {
  analyzer_name = "${var.efs_name}-analyzer"
  type          = "ACCOUNT"

  tags = merge(var.tags, {
    Name = "${var.efs_name}-analyzer"
  })
}