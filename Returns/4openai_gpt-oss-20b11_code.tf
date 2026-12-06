
terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

# AWS provider configuration
provider "aws" {
  region = var.region
}

# Random provider for unique bucket suffix
provider "random" {}

# Variables
variable "region" {
  description = "AWS region to deploy resources in."
  type        = string
  default     = "us-east-1"
}

variable "bucket_prefix" {
  description = "Prefix for the S3 bucket name."
  type        = string
  default     = "my-versioned-bucket"
}

# Generate a short random suffix for uniqueness
resource "random_id" "bucket_suffix" {
  byte_length = 4
}

# Create the S3 bucket
resource "aws_s3_bucket" "example" {
  bucket = "${var.bucket_prefix}-${random_id.bucket_suffix.hex}"
  acl    = "private"

  tags = {
    Name        = "VersionedBucket"
    Environment = "Dev"
  }
}

# Enable versioning on the bucket
resource "aws_s3_bucket_versioning" "example" {
  bucket = aws_s3_bucket.example.id
  status = "Enabled"
}

# Output the bucket name
output "bucket_name" {
  description = "The name of the created S3 bucket."
  value       = aws_s3_bucket.example.id
}