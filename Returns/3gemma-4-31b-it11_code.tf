
# ==============================================================================
# Terraform Configuration: AWS EFS Regional Replication
# ==============================================================================

# Variables with default values
variable "region_source" {
  description = "The AWS region for the primary EFS file system"
  type        = string
  default     = "us-east-1"
}

variable "region_replica" {
  description = "The AWS region for the replica EFS file system"
  type        = string
  default     = "us-west-2" # us-west-3 is not a standard public region; using us-west-2
}

variable "vpc_cidr" {
  description = "CIDR block for the VPCs"
  type        = string
  default     = "10.0.0.0/16"
}

# Provider Configuration
provider "aws" {
  region = var.region_source
}

provider "aws" {
  alias  = "replica"
  region = var.region_replica
}

# ------------------------------------------------------------------------------
# Source Infrastructure (us-east-1)
# ------------------------------------------------------------------------------

resource "aws_vpc" "source_vpc" {
  cidr_block = var.vpc_cidr
  tags = {
    Name = "efs-source-vpc"
  }
}

resource "aws_subnet" "source_subnet" {
  vpc_id     = aws_vpc.source_vpc.id
  cidr_block = "10.0.1.0/24"
  tags = {
    Name = "efs-source-subnet"
  }
}

resource "aws_efs_file_system" "source_efs" {
  creation_token = "source-efs-token"
  encrypted      = true
  tags = {
    Name = "Primary-EFS"
  }
}

resource "aws_efs_mount_target" "source_mount" {
  file_system_id = aws_efs_file_system.source_efs.id
  subnet_id      = aws_subnet.source_subnet.id
  security_groups = [] # In a production env, define a security group allowing port 2049
}

# ------------------------------------------------------------------------------
# Replica Infrastructure (us-west-2)
# ------------------------------------------------------------------------------

resource "aws_vpc" "replica_vpc" {
  provider   = aws.replica
  cidr_block = var.vpc_cidr
  tags = {
    Name = "efs-replica-vpc"
  }
}

resource "aws_subnet" "replica_subnet" {
  provider   = aws.replica
  vpc_id     = aws_vpc.replica_vpc.id
  cidr_block = "10.0.1.0/24"
  tags = {
    Name = "efs-replica-subnet"
  }
}

resource "aws_efs_file_system" "replica_efs" {
  provider       = aws.replica
  creation_token = "replica-efs-token"
  encrypted      = true
  tags = {
    Name = "Replica-EFS"
  }
}

resource "aws_efs_mount_target" "replica_mount" {
  provider       = aws.replica
  file_system_id = aws_efs_file_system.replica_efs.id
  subnet_id      = aws_subnet.replica_subnet.id
  security_groups = [] # In a production env, define a security group allowing port 2049
}

# ------------------------------------------------------------------------------
# EFS Replication Logic
# ------------------------------------------------------------------------------

# The replication resource must be created in the source region
resource "aws_efs_replication" "efs_replication" {
  source_file_system_id      = aws_efs_file_system.source_efs.id
  destination_file_system_id = aws_efs_file_system.replica_efs.id
}

# Outputs for verification
output "source_efs_id" {
  value = aws_efs_file_system.source_efs.id
}

output "replica_efs_id" {
  value = aws_efs_file_system.replica_efs.id
}

output "replication_id" {
  value = aws_efs_replication.efs_replication.id
}