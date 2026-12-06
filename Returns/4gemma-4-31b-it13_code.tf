
# Provider Configuration
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# Variables
variable "aws_region" {
  description = "The AWS region to deploy the resources in."
  type        = string
  default     = "us-east-1"
}

variable "bucket_name" {
  description = "The name of the S3 bucket. Must be globally unique."
  type        = string
  default     = "terraform-ai-secure-versioned-bucket-20231027"
}

variable "environment" {
  description = "Environment tag for the resources."
  type        = string
  default     = "Production"
}

# --- KMS Key for S3 Encryption ---
resource "aws_kms_key" "s3_key" {
  description             = "KMS key for S3 bucket encryption"
  deletion_window_in_days = 30
  enable_key_rotation     = true

  tags = {
    Name        = "s3-encryption-key"
    Environment = var.environment
    ManagedBy   = "TerraformAI"
  }
}

resource "aws_kms_alias" "s3_key_alias" {
  name          = "alias/s3-secure-storage-key"
  target_key_id = aws_kms_key.s3_key.key_id
}

# --- Logging Bucket ---
# A separate bucket to store access logs for the main bucket
resource "aws_s3_bucket" "log_bucket" {
  bucket = "${var.bucket_name}-logs"

  tags = {
    Name        = "S3 Access Logs"
    Environment = var.environment
    ManagedBy   = "TerraformAI"
  }
}

resource "aws_s3_bucket_public_access_block" "log_bucket_public_access_block" {
  bucket = aws_s3_bucket.log_bucket.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "log_bucket_ownership" {
  bucket = aws_s3_bucket.log_bucket.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# --- Main S3 Bucket ---
resource "aws_s3_bucket" "secure_bucket" {
  bucket = var.bucket_name

  tags = {
    Name        = var.bucket_name
    Environment = var.environment
    ManagedBy   = "TerraformAI"
  }
}

# Disable ACLs (fixes "Insecure Configurations: Ensure access control lists are disabled")
resource "aws_s3_bucket_ownership_controls" "ownership_controls" {
  bucket = aws_s3_bucket.secure_bucket.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Enable Versioning
resource "aws_s3_bucket_versioning" "versioning_config" {
  bucket = aws_s3_bucket.secure_bucket.id
  versioning_configuration {
    status = "Enabled"
  }
}

# Use Customer Managed Key for Encryption (fixes "S3 encryption should use Customer Managed Keys")
resource "aws_s3_bucket_server_side_encryption_configuration" "encryption_config" {
  bucket = aws_s3_bucket.secure_bucket.id

  rule {
    apply_server_side_encryption_by_default {
      kms_master_key_id = aws_kms_key.s3_key.arn
      sse_algorithm     = "aws:kms"
    }
  }
}

# Block Public Access
resource "aws_s3_bucket_public_access_block" "public_access_block" {
  bucket = aws_s3_bucket.secure_bucket.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Enable S3 Bucket Logging (fixes "S3 Bucket Logging Disabled")
resource "aws_s3_bucket_logging" "logging_config" {
  bucket = aws_s3_bucket.secure_bucket.id

  target_bucket = aws_s3_bucket.log_bucket.id
  target_prefix = "log/"
}

# --- IAM Access Analyzer ---
# Enables account-level analysis of resource shares (fixes "IAM Access Analyzer Not Enabled")
resource "aws_accessanalyzer_analyzer" "account_analyzer" {
  analyzer_name = "terraform-ai-account-analyzer"
  type          = "ACCOUNT"

  tags = {
    Environment = var.environment
    ManagedBy   = "TerraformAI"
  }
}