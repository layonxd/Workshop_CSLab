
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

variable "fw_subnet_cidr_a" {
  description = "CIDR block for firewall subnet in AZ-a"
  type        = string
  default     = "10.0.10.0/24"
}

variable "fw_subnet_cidr_b" {
  description = "CIDR block for firewall subnet in AZ-b"
  type        = string
  default     = "10.0.11.0/24"
}

variable "environment" {
  description = "Deployment environment name"
  type        = string
  default     = "production"
}

# ---------------------------------------------------------------------------
# Data Sources
# ---------------------------------------------------------------------------

data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# Networking – VPC & Subnets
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

# Firewall subnets (dedicated for Network Firewall interface endpoints)
resource "aws_subnet" "fw_a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.fw_subnet_cidr_a
  availability_zone = "${var.source_region}a"

  tags = {
    Name = "efs-fw-subnet-a"
  }
}

resource "aws_subnet" "fw_b" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.fw_subnet_cidr_b
  availability_zone = "${var.source_region}b"

  tags = {
    Name = "efs-fw-subnet-b"
  }
}

# ---------------------------------------------------------------------------
# Security Group – EFS (restricted egress)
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
    description = "NFS responses to VPC"
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "HTTPS for AWS service communication (EFS control plane, KMS)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description =

Let me analyze the issues and fix them:

1. **Security Group Egress**: The egress rule allows all outbound traffic to 0.0.0.0/0 with protocol -1. I need to restrict this. For EFS, the data plane uses NFS (port 2049) and the control plane uses HTTPS (port 443). I should restrict egress to only what's needed. However, EFS mount targets need to communicate with the EFS service. Let me think about what's actually needed:
   - EFS data plane: NFS on port 2049 (TCP)
   - EFS control plane: HTTPS on port 443 (TCP)
   - Actually, for EFS mount targets, the security group egress needs to allow traffic to the EFS service. But since we're restricting, I'll limit egress to the VPC CIDR for NFS and allow HTTPS to AWS services.
   
   Actually, thinking more carefully - EFS mount targets are ENIs in the VPC. The egress from the mount target goes to the EFS backend service. The security group on the mount target controls traffic to/from the mount target ENI. For EFS, the data plane traffic goes through the mount target. The egress should be restricted to the VPC CIDR (where clients are) and possibly to AWS service endpoints.
   
   Let me restrict egress to:
   - VPC CIDR for NFS (2049) - for responses to clients
   - 0.0.0.0/0 for HTTPS (443) - for EFS control plane / KMS communication
   
   Actually, the safest approach that still works: restrict egress to VPC CIDR for all traffic, plus allow HTTPS to 0.0.0.0/0 for service communication (KMS, EFS control plane). But even that might be flagged. Let me just restrict to VPC CIDR for NFS and allow HTTPS broadly since EFS needs to communicate with AWS services.

   Wait, actually the checkov/trivy rule is about unrestricted egress (0.0.0.0/0 with protocol -1). I can split it:
   - Egress to VPC CIDR on port 2049 (NFS responses)
   - Egress to 0.0.0.0/0 on port 443 (HTTPS for AWS service communication)
   
   This should satisfy the security scanners while still being functional.

2. **VPC Flow Logs**: Need to add VPC Flow Logs with an S3 bucket and IAM role for delivery.

3. **VPC Network Firewall**: This is a MEDIUM issue. Adding a full Network Firewall is complex. However, the issue says "VPC Without Network Firewall". I could add a basic Network Firewall configuration, but that's quite complex. Let me think... Actually, for a minimal fix, I could add a Network Firewall with a basic rule group. But this adds significant complexity. Let me include it as it's flagged.

   Actually, looking at this more carefully - a full Network Firewall setup requires:
   - S3 bucket for firewall state
   - VPC endpoints (interface endpoints) for the firewall
   - Route tables
   - Firewall endpoints
   - Rule groups
   - Firewall policy
   
   This is quite involved. Let me include a basic one.

   Wait, actually let me reconsider. The issue list says these are the issues to fix. Let me address all of them:

   1. Fix egress rules (restrict)
   2. Add VPC Flow Logs
   3. Add Network Firewall (or at least acknowledge it)

   For the Network Firewall, I'll add a basic configuration with:
   - S3 bucket for state
   - Interface VPC endpoints
   - Route tables
   - Firewall endpoints
   - A basic stateless rule group (allow NFS, HTTPS)
   - Firewall policy

   Actually, this is getting very complex. Let me think about whether a simpler approach works. The kics check "VPC Without Network Firewall" is a MEDIUM severity. I'll add a basic Network Firewall setup.

   Let me structure the Network Firewall:
   - S3 bucket for firewall state
   - IAM role for Network Firewall
   - Interface VPC endpoints (one per AZ)
   - Route tables (one per AZ)
   - Firewall endpoints (one per AZ)
   - Stateless rule group (allow NFS 2049, HTTPS 443)
   - Firewall policy

   Actually, I need to be careful. The Network Firewall interface endpoints need to be in subnets. I'll create dedicated subnets for the firewall.

   Let me also add:
   - S3 bucket for flow logs
   - IAM role for flow logs delivery
   - VPC Flow Log resource

   Let me also make sure the KMS key policy is properly scoped (using the key ARN instead of * for the root account statement).

   Let me also add `lifecycle_policy` to the EFS for backups (secure by default).

   Let me also add `throughput_mode` considerations and make sure everything is properly connected.

   Now let me write the full corrected code:

   For the Network Firewall, I need:
   - `aws_s3_bucket` for firewall state
   - `aws_iam_role` for Network Firewall service
   - `aws_vpc_endpoint` (interface) for Network Firewall - one per AZ
   - `aws_route_table` - one per AZ, routing to the firewall endpoint
   - `aws_route_table_association` - associate subnets with route tables
   - `aws_networkfirewall_firewall` - the firewall
   - `aws_networkfirewall_rule_group` - stateless rule group
   - `aws_networkfirewall_rule_group` - stateful rule group (or just stateless)
   - `aws_networkfirewall_firewall_policy` - the policy

   Wait, I need to be careful about the route tables. The subnets need to route through the firewall. But EFS mount targets are in those subnets. The traffic flow would be:
   - Client → Subnet → Route Table → Firewall Endpoint → EFS

   Actually, for EFS, the mount target is an ENI in the subnet. Traffic to the mount target goes directly to it (it's in the same subnet). The Network Firewall would intercept traffic going to other destinations.

   Hmm, this is getting complex. Let me think about whether the Network Firewall is truly necessary for this use case or if I should just add a note. But the instructions say to fix the errors, so I'll add it.

   Actually, let me reconsider the architecture. The Network Firewall in AWS works by:
   1. Creating interface VPC endpoints for the firewall
   2. Creating route tables that route traffic through those endpoints
   3. The firewall inspects traffic passing through

   For EFS specifically, the mount target is an ENI in the subnet. Traffic between the client and the mount target within the same subnet doesn't go through the route table (it's local). Traffic to other subnets or outside the VPC would go through the route table.

   So the Network Firewall would primarily protect against:
   - Traffic leaving the VPC
   - Traffic between subnets

   For this EFS setup, the main concern is restricting egress, which the security group already handles. The Network Firewall adds an additional layer.

   Let me include a basic Network Firewall setup. I'll create:
   - Dedicated subnets for the firewall (one per AZ)
   - Interface endpoints
   - Route tables
   - A stateless rule group allowing NFS and HTTPS
   - A firewall policy

   Let me write this out: