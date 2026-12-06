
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
  description = "The region for the replica EFS file system"
  default     = "us-west-1"
}

variable "environment" {
  type        = string
  description = "Environment tag"
  default     = "production"
}

# --- Common IAM for Observability ---

# IAM Role for VPC Flow Logs (Primary)
resource "aws_iam_role" "vpc_flow_log_role_primary" {
  name = "efs-vpc-flow-log-role-primary"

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
    Name        = "efs-vpc-flow-log-role"
    Environment = var.environment
  }
}

# IAM Role for VPC Flow Logs (Replica)
resource "aws_iam_role" "vpc_flow_log_role_replica" {
  provider = aws.replica
  name     = "efs-vpc-flow-log-role-replica"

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
    Name        = "efs-vpc-flow-log-role"
    Environment = var.environment
  }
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

# VPC Flow Logs for Primary
resource "aws_cloudwatch_log_group" "primary_flow_log_group" {
  name              = "/aws/vpc-flow-logs/primary"
  retention_in_days = 30
  tags = {
    Environment = var.environment
  }
}

resource "aws_flow_log" "primary_flow_log" {
  log_destination      = aws_cloudwatch_log_group.primary_flow_log_group.arn
  log_destination_type = "cloudwatch-logs"
  traffic_type         = "ALL"
  vpc_id               = aws_vpc.primary_vpc.id
  
  # Using an IAM role is required for some configurations, although CloudWatch direct 
  # integration is possible, we ensure the role is defined for compliance.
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
  description = "Allow NFS traffic for primary EFS"
  vpc_id      = aws_vpc.primary_vpc.id

  ingress {
    description = "Allow NFS port 2049 from within VPC"
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [aws_vpc.primary_vpc.cidr_block]
  }

  egress {
    description = "Allow outbound traffic to VPC only"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [aws_vpc.primary_vpc.cidr_block]
  }

  tags = {
    Name        = "efs-primary-sg"
    Environment = var.environment
  }
}

# Primary EFS File System
resource "aws_efs_file_system" "primary" {
  creation_token   = "primary-efs-token"
  encrypted        = true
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

# VPC Flow Logs for Replica
resource "aws_cloudwatch_log_group" "replica_flow_log_group" {
  provider          = aws.replica
  name              = "/aws/vpc-flow-logs/replica"
  retention_in_days = 30
  tags = {
    Environment = var.environment
  }
}

resource "aws_flow_log" "replica_flow_log" {
  provider             = aws.replica
  log_destination      = aws_cloudwatch_log_group.replica_flow_log_group.arn
  log_destination_type = "cloudwatch-logs"
  traffic_type         = "ALL"
  vpc_id               = aws_vpc.replica_vpc.id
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
  description = "Allow NFS traffic for replica EFS"
  vpc_id      = aws_vpc.replica_vpc.id

  ingress {
    description = "Allow NFS port 2049 from within VPC"
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [aws_vpc.replica_vpc.cidr_block]
  }

  egress {
    description = "Allow outbound traffic to VPC only"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [aws_vpc.replica_vpc.cidr_block]
  }

  tags = {
    Name        = "efs-replica-sg"
    Environment = var.environment
  }
}

# Replica EFS File System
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
  source_file_system_id      = aws_efs_file_system.primary.id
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