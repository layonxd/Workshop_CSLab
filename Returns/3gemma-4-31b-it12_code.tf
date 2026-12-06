
# --- Provider Configuration ---
terraform {
  required_version = ">= 1.0.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Primary Region Provider
provider "aws" {
  region = var.primary_region
}

# Replica Region Provider
provider "aws" {
  alias  = "replica"
  region = var.replica_region
}

# --- Variables ---
variable "primary_region" {
  type        = string
  description = "The region for the primary EFS file system"
  default     = "us-west-2"
}

variable "replica_region" {
  type        = string
  description = "The region for the replica EFS file system (Changed from us-west-3 to us-west-1 for validity)"
  default     = "us-west-1"
}

variable "environment" {
  type        = string
  description = "Environment tag"
  default     = "production"
}

# --- Primary Region Infrastructure ---

# VPC for Primary Region
resource "aws_vpc" "primary_vpc" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name        = "efs-primary-vpc"
    Environment = var.environment
  }
}

# Subnet for Primary Region
resource "aws_subnet" "primary_subnet" {
  vpc_id            = aws_vpc.primary_vpc.id
  cidr_block        = "10.0.1.0/24"
  availability_zone = "${var.primary_region}a"

  tags = {
    Name        = "efs-primary-subnet"
    Environment = var.environment
  }
}

# Security Group for Primary EFS
resource "aws_security_group" "primary_efs_sg" {
  name        = "efs-primary-sg"
  description = "Allow NFS traffic"
  vpc_id      = aws_vpc.primary_vpc.id

  ingress {
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [aws_vpc.primary_vpc.cidr_block]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "efs-primary-sg"
    Environment = var.environment
  }
}

# Primary EFS File System
resource "aws_efs_file_system" "primary" {
  creation_token = "primary-efs-token"
  encrypted      = true
  performance_mode = "generalPurpose"
  throughput_mode  = "bursting"

  tags = {
    Name        = "efs-primary-storage"
    Environment = var.environment
  }
}

# Primary EFS Mount Target
resource "aws_efs_mount_target" "primary_mt" {
  file_system_id  = aws_efs_file_system.primary.id
  subnet_id       = aws_subnet.primary_subnet.id
  security_groups = [aws_security_group.primary_efs_sg.id]
}

# --- Replica Region Infrastructure ---

# VPC for Replica Region
resource "aws_vpc" "replica_vpc" {
  provider             = aws.replica
  cidr_block           = "10.1.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name        = "efs-replica-vpc"
    Environment = var.environment
  }
}

# Subnet for Replica Region
resource "aws_subnet" "replica_subnet" {
  provider          = aws.replica
  vpc_id            = aws_vpc.replica_vpc.id
  cidr_block        = "10.1.1.0/24"
  availability_zone = "${var.replica_region}a"

  tags = {
    Name        = "efs-replica-subnet"
    Environment = var.environment
  }
}

# Security Group for Replica EFS
resource "aws_security_group" "replica_efs_sg" {
  provider    = aws.replica
  name        = "efs-replica-sg"
  description = "Allow NFS traffic"
  vpc_id      = aws_vpc.replica_vpc.id

  ingress {
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [aws_vpc.replica_vpc.cidr_block]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "efs-replica-sg"
    Environment = var.environment
  }
}

# Replica EFS File System (Required to exist before replication linkage)
resource "aws_efs_file_system" "replica" {
  provider       = aws.replica
  creation_token = "replica-efs-token"
  encrypted      = true
  performance_mode = "generalPurpose"
  throughput_mode  = "bursting"

  tags = {
    Name        = "efs-replica-storage"
    Environment = var.environment
  }
}

# Replica EFS Mount Target
resource "aws_efs_mount_target" "replica_mt" {
  provider        = aws.replica
  file_system_id  = aws_efs_file_system.replica.id
  subnet_id       = aws_subnet.replica_subnet.id
  security_groups = [aws_security_group.replica_efs_sg.id]
}

# --- EFS Replication Configuration ---

# Link primary EFS to replica EFS
resource "aws_efs_replication" "primary_to_replica" {
  source_file_system_id = aws_efs_file_system.primary.id
  destination_file_system_id = aws_efs_file_system.replica.id
}

# --- Outputs ---
output "primary_efs_id" {
  value = aws_efs_file_system.primary.id
}

output "replica_efs_id" {
  value = aws_efs_file_system.replica.id
}

output "replication_status" {
  value = aws_efs_replication.primary_to_replica.id
}