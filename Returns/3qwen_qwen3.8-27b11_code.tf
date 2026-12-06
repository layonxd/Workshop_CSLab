
terraform {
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

# ---------------------------------------------------------------------------
# Variables
# ---------------------------------------------------------------------------
variable "project_name" {
  description = "Project name used for tagging and naming resources"
  type        = string
  default     = "efs-replica-project"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPCs"
  type        = string
  default     = "10.0.0.0/16"
}

variable "subnet_cidr_az1" {
  description = "CIDR block for the first subnet"
  type        = string
  default     = "10.0.1.0/24"
}

variable "subnet_cidr_az2" {
  description = "CIDR block for the second subnet"
  type        = string
  default     = "10.0.2.0/24"
}

variable "efs_performance_mode" {
  description = "EFS performance mode (generalPurpose or maxIO)"
  type        = string
  default     = "generalPurpose"
}

variable "efs_throughput_mode" {
  description = "EFS throughput mode (bursting or provisioned)"
  type        = string
  default     = "bursting"
}

# ---------------------------------------------------------------------------
# KMS Key for EFS encryption (primary region)
# ---------------------------------------------------------------------------
resource "aws_kms_key" "primary" {
  description             = "KMS key for primary EFS file system"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  tags = {
    Name = "${var.project_name}-primary-efs-kms"
  }
}

resource "aws_kms_alias" "primary" {
  name          = "alias/${var.project_name}-primary-efs"
  target_key_id = aws_kms_key.primary.arn
}

# ---------------------------------------------------------------------------
# KMS Key for EFS encryption (replica region)
# ---------------------------------------------------------------------------
resource "aws_kms_key" "replica" {
  description             = "KMS key for replica EFS file system"
  deletion_window_in_days = 7
  enable_key_rotation     = true
  region                  = "us-west-3"

  tags = {
    Name = "${var.project_name}-replica-efs-kms"
  }
}

resource "aws_kms_alias" "replica" {
  name          = "alias/${var.project_name}-replica-efs"
  target_key_id = aws_kms_key.replica.arn
  region        = "us-west-3"
}

# ===========================================================================
# PRIMARY EFS – us-east-1
# ===========================================================================

resource "aws_vpc" "primary" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.project_name}-primary-vpc"
  }
}

resource "aws_subnet" "primary_az1" {
  vpc_id            = aws_vpc.primary.id
  cidr_block        = var.subnet_cidr_az1
  availability_zone = "us-east-1a"

  tags = {
    Name = "${var.project_name}-primary-subnet-az1"
  }
}

resource "aws_subnet" "primary_az2" {
  vpc_id            = aws_vpc.primary.id
  cidr_block        = var.subnet_cidr_az2
  availability_zone = "us-east-1b"

  tags = {
    Name = "${var.project_name}-primary-subnet-az2"
  }
}

resource "aws_security_group" "primary_efs" {
  name        = "${var.project_name}-primary-efs-sg"
  description = "Allow NFS access to primary EFS"
  vpc_id      = aws_vpc.primary.id

  ingress {
    description = "NFS from within VPC"
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-primary-efs-sg"
  }
}

resource "aws_efs_file_system" "primary" {
  creation_token   = "${var.project_name}-primary-efs"
  performance_mode = var.efs_performance_mode
  throughput_mode  = var.efs_throughput_mode
  encrypted        = true
  kms_key_id       = aws_kms_key.primary.id

  lifecycle_policy {
    transition_to_IA = "AFTER_7_DAYS"
  }

  tags = {
    Name        = "${var.project_name}-primary-efs"
    Role        = "Primary"
    Project     = var.project_name
  }
}

resource "aws_efs_mount_target" "primary_az1" {
  file_system_id  = aws_efs_file_system.primary.id
  subnet_id       = aws_subnet.primary_az1.id
  security_groups = [aws_security_group.primary_efs.id]
}

resource "aws_efs_mount_target" "primary_az2" {
  file_system_id  = aws_efs_file_system.primary.id
  subnet_id       = aws_subnet.primary_az2.id
  security_groups = [aws_security_group.primary_efs.id]
}

# ===========================================================================
# REPLICA EFS – us-west-3 (Regional Storage)
# ===========================================================================

resource "aws_vpc" "replica" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  region               = "us-west-3"

  tags = {
    Name = "${var.project_name}-replica-vpc"
  }
}

resource "aws_subnet" "replica_az1" {
  vpc_id            = aws_vpc.replica.id
  cidr_block        = var.subnet_cidr_az1
  availability_zone = "us-west-3a"
  region            = "us-west-3"

  tags = {
    Name = "${var.project_name}-replica-subnet-az1"
  }
}

resource "aws_subnet" "replica_az2" {
  vpc_id            = aws_vpc.replica.id
  cidr_block        = var.subnet_cidr_az2
  availability_zone = "us-west-3b"
  region            = "us-west-3"

  tags = {
    Name = "${var.project_name}-replica-subnet-az2"
  }
}

resource "aws_security_group" "replica_efs" {
  name        = "${var.project_name}-replica-efs-sg"
  description = "Allow NFS access to replica EFS"
  vpc_id      = aws_vpc.replica.id
  region      = "us-west-3"

  ingress {
    description = "NFS from within VPC"
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-replica-efs-sg"
  }
}

resource "aws_efs_file_system" "replica" {
  creation_token   = "${var.project_name}-replica-efs"
  performance_mode = var.efs_performance_mode
  throughput_mode  = var.efs_throughput_mode
  encrypted        = true
  kms_key_id       = aws_kms_key.replica.id
  region           = "us-west-3"

  lifecycle_policy {
    transition_to_IA = "AFTER_7_DAYS"
  }

  tags = {
    Name        = "${var.project_name}-replica-efs"
    Role        = "Replica"
    Project     = var.project_name
    Replicates  = aws_efs_file_system.primary.id
  }
}

resource "aws_efs_mount_target" "replica_az1" {
  file_system_id  = aws_efs_file_system.replica.id
  subnet_id       = aws_subnet.replica_az1.id
  security_groups = [aws_security_group.replica_efs.id]
  region          = "us-west-3"
}

resource "aws_efs_mount_target" "replica_az2" {
  file_system_id  = aws_efs_file_system.replica.id
  subnet_id       = aws_subnet.replica_az2.id
  security_groups = [aws_security_group.replica_efs.id]
  region          = "us-west-3"
}

# ---------------------------------------------------------------------------
# IAM Role – allows EC2 instances to mount EFS (both regions)
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "efs_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "efs_ec2" {
  name               = "${var.project_name}-efs-ec2-role"
  assume_role_policy = data.aws_iam_policy_document.efs_assume_role.json

  tags = {
    Name    = "${var.project_name}-efs-ec2-role"
    Project = var.project_name
  }
}

data "aws_iam_policy_document" "efs_ec2_permissions" {
  statement {
    actions = [
      "elasticfilesystem:ClientRootAccess",
      "elasticfilesystem:ClientWrite",
      "elasticfilesystem:ClientMount",
      "kms:Decrypt",
      "kms:GenerateDataKey",
    ]

    resources = [
      aws_efs_file_system.primary.arn,
      aws_efs_file_system.replica.arn,
      aws_kms_key.primary.arn,
      aws_kms_key.replica.arn,
    ]
  }
}

resource "aws_iam_role_policy" "efs_ec2_policy" {
  name   = "${var.project_name}-efs-ec2-policy"
  role   = aws_iam_role.efs_ec2.id
  policy = data.aws_iam_policy_document.efs_ec2_permissions.json
}

# ---------------------------------------------------------------------------
# Outputs
# ---------------------------------------------------------------------------
output "primary_efs_id" {
  description = "ID of the primary EFS file system"
  value       = aws_efs_file_system.primary.id
}

output "primary_efs_dns_name" {
  description = "DNS name of the primary EFS file system"
  value       = aws_efs_file_system.primary.dns_name
}

output "replica_efs_id" {
  description = "ID of the replica EFS file system (us-west-3)"
  value       = aws_efs_file_system.replica.id
}

output "replica_efs_dns_name" {
  description = "DNS name of the replica EFS file system"
  value       = aws_efs_file_system.replica.dns_name
}

output "primary_mount_target_dns" {
  description = "DNS names of primary EFS mount targets"
  value       = [aws_efs_mount_target.primary_az1.dns_name, aws_efs_mount_target.primary_az2.dns_name]
}

output "replica_mount_target_dns" {
  description = "DNS names of replica EFS mount targets"
  value       = [aws_efs_mount_target.replica_az1.dns_name, aws_efs_mount_target.replica_az2.dns_name]
}

output "iam_role_arn" {
  description = "ARN of the IAM role for EC2 to mount EFS"
  value       = aws_iam_role.efs_ec2.arn
}