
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
  }
}

provider "aws" {
  # Primary region where the source EFS will be created
  region = var.primary_region
}

#################
# Input Variables #
#################
variable "primary_region" {
  description = "AWS region for the primary EFS file system."
  type        = string
  default     = "us-west-2"
}

variable "replica_region" {
  description = "AWS region for the replica EFS file system. (us-west-3 does not exist, using us-east-1 instead)"
  type        = string
  default     = "us-east-1"
}

variable "efs_name" {
  description = "Name tag for the EFS file system."
  type        = string
  default     = "example-efs"
}

variable "performance_mode" {
  description = "Performance mode for the EFS file system."
  type        = string
  default     = "generalPurpose"
}

variable "throughput_mode" {
  description = "Throughput mode for the EFS file system."
  type        = string
  default     = "bursting"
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
  description = "Allow NFS traffic for EFS"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "NFS from VPC CIDR"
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

  tags = {
    Name = "${var.efs_name}-sg"
  }
}

#################################
# IAM Role for EFS Replication  #
#################################
resource "aws_iam_role" "efs_replication_role" {
  name = "${var.efs_name}-replication-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "elasticfilesystem.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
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
          "elasticfilesystem:TagResource",
          "elasticfilesystem:UntagResource"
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
# Primary EFS File System #
#########################
resource "aws_efs_file_system" "primary" {
  creation_token   = var.efs_name
  performance_mode = var.performance_mode
  throughput_mode  = var.throughput_mode

  lifecycle_policy {
    transition_to_ia = "AFTER_30_DAYS"
  }

  tags = {
    Name = var.efs_name
  }
}

#########################
# Mount Targets (Primary) #
#########################
resource "aws_efs_mount_target" "primary" {
  for_each       = toset(data.aws_subnet_ids.default.ids)
  file_system_id = aws_efs_file_system.primary.id
  subnet_id      = each.value
  security_groups = [aws_security_group.efs_sg.id]
}

#########################################
# Replication Configuration (Cross‑Region) #
#########################################
resource "aws_efs_replication_configuration" "replica" {
  source_file_system_id = aws_efs_file_system.primary.id
  destination_region    = var.replica_region

  # The role that EFS will assume to perform replication
  replication_configuration {
    role_arn = aws_iam_role.efs_replication_role.arn
  }

  # Optional: you can specify a KMS key for encryption at rest in the destination region
  # kms_key_id = "arn:aws:kms:${var.replica_region}:<account-id>:key/<key-id>"
}

#########################################
# Output Values #
#########################################
output "primary_efs_id" {
  description = "ID of the primary EFS file system."
  value       = aws_efs_file_system.primary.id
}

output "replication_configuration_id" {
  description = "ID of the EFS replication configuration."
  value       = aws_efs_replication_configuration.replica.id
}