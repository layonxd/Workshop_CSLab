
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

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name = "${var.efs_name}-sg"
  })
}

#########################
# Primary EFS File System #
#########################
resource "aws_efs_file_system" "primary" {
  creation_token = var.efs_name
  encrypted      = true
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

  # The role that EFS will assume to perform replication
  replication_configuration {
    destination {
      region = var.replica_region
    }

    # Optional: you can set a KMS key for encryption at rest in the replica.
    # If omitted, the default AWS managed key is used.
  }

  # Attach the IAM role created above
  replication_configuration {
    # The role ARN must be supplied in the top‑level argument `replication_configuration` block
    # as `role_arn`. Terraform's provider expects this attribute.
    role_arn = aws_iam_role.efs_replication_role.arn
  }

  tags = merge(var.tags, {
    Name = "${var.efs_name}-replica"
  })
}