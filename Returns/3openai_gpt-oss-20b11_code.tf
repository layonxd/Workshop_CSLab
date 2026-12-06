
#########################
# Provider Configuration
#########################
provider "aws" {
  region = "us-east-1"
}

provider "aws" {
  alias  = "uswest3"
  region = "us-west-3"
}

#########################
# Data Sources
#########################
# Default VPC and subnets in us-east-1
data "aws_vpc" "default" {
  default = true
}

data "aws_subnet_ids" "default" {
  vpc_id = data.aws_vpc.default.id
}

# Default VPC and subnets in us-west-3
data "aws_vpc" "default_uswest3" {
  provider = aws.uswest3
  default  = true
}

data "aws_subnet_ids" "default_uswest3" {
  provider = aws.uswest3
  vpc_id   = data.aws_vpc.default_uswest3.id
}

#########################
# Security Groups
#########################
# Security group for source EFS (us-east-1)
resource "aws_security_group" "efs_sg" {
  name        = "efs-sg"
  description = "Allow NFS traffic"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "efs-sg"
  }
}

# Security group for destination EFS (us-west-3)
resource "aws_security_group" "efs_sg_uswest3" {
  provider    = aws.uswest3
  name        = "efs-sg-uswest3"
  description = "Allow NFS traffic"
  vpc_id      = data.aws_vpc.default_uswest3.id

  ingress {
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "efs-sg-uswest3"
  }
}

#########################
# EFS File Systems
#########################
# Source EFS in us-east-1
resource "aws_efs_file_system" "source_efs" {
  performance_mode = "generalPurpose"
  encrypted        = true

  tags = {
    Name = "source-efs"
  }
}

# Destination EFS in us-west-3
resource "aws_efs_file_system" "dest_efs" {
  provider         = aws.uswest3
  performance_mode = "generalPurpose"
  encrypted        = true

  tags = {
    Name = "dest-efs"
  }
}

#########################
# Mount Targets
#########################
# Mount target for source EFS
resource "aws_efs_mount_target" "source_mount" {
  file_system_id  = aws_efs_file_system.source_efs.id
  subnet_id       = element(data.aws_subnet_ids.default.ids, 0)
  security_groups = [aws_security_group.efs_sg.id]
}

# Mount target for destination EFS
resource "aws_efs_mount_target" "dest_mount" {
  provider        = aws.uswest3
  file_system_id  = aws_efs_file_system.dest_efs.id
  subnet_id       = element(data.aws_subnet_ids.default_uswest3.ids, 0)
  security_groups = [aws_security_group.efs_sg_uswest3.id]
}

#########################
# Replication Configuration
#########################
resource "aws_efs_replication_configuration" "replication" {
  source_file_system_id      = aws_efs_file_system.source_efs.id
  destination_file_system_id = aws_efs_file_system.dest_efs.id

  tags = {
    Name = "efs-replication"
  }
}