
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Provider configuration
provider "aws" {
  region = "us-east-1"
}

# Variables with default values
variable "bucket_name" {
  description = "The name of the S3 bucket. Must be globally unique."
  type        = string
  default     = "terraform-ai-versioned-storage-bucket-20231027"
}

# Create the S3 Bucket
resource "aws_s3_bucket" "my_versioned_bucket" {
  bucket = var.bucket_name

  tags = {
    Name        = "Versioned Bucket"
    Environment = "Dev"
    ManagedBy   = "TerraformAI"
  }
}

# Enable Versioning for the bucket
resource "aws_s3_bucket_versioning" "versioning_configuration" {
  bucket = aws_s3_bucket.my_versioned_bucket.id
  
  versioning_configuration {
    status = "Enabled"
  }
}

# Ensure the bucket is private by blocking all public access
resource "aws_s3_bucket_public_access_block" "public_access_block" {
  bucket = aws_s3_bucket.my_versioned_bucket.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Output the bucket name and ARN for verification
output "bucket_name" {
  value       = aws_s3_bucket.my_versioned_bucket.id
  description = "The name of the created S3 bucket"
}

output "bucket_arn" {
  value       = aws_s3_bucket.my_versioned_bucket.arn
  description = "The ARN of the created S3 bucket"
}