
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.5"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ---------------------------------------------------------------------------
# Data Sources
# ---------------------------------------------------------------------------

data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# Variables
# ---------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region to deploy resources into"
  type        = string
  default     = "us-east-1"
}

variable "bucket_name_prefix" {
  description = "Prefix for the S3 bucket name"
  type        = string
  default     = "secure-data"
}

variable "tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
  default = {
    Project     = "terraform-s3"
    Environment = "production"
    ManagedBy   = "terraform"
  }
}

# ---------------------------------------------------------------------------
# Random suffix for globally-unique bucket names
# ---------------------------------------------------------------------------

resource "random_string" "suffix" {
  length  = 8
  special = false
  upper   = false
}

# ---------------------------------------------------------------------------
# KMS Key (Customer-Managed) for SSE-KMS
# ---------------------------------------------------------------------------

resource "aws_kms_key" "s3" {
  description             = "KMS key for S3 bucket encryption (SSE-KMS)"
  deletion_window_in_days = 30
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EnableRootAccountManagement"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "AllowS3ServiceToUseKey"
        Effect = "Allow"
        Principal = {
          Service = "s3.amazonaws.com"
        }
        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:DescribeKey"
        ]
        Resource = "*"
      }
    ]
  })

  tags = merge(var.tags, {
    Name = "s3-encryption-key"
  })
}

resource "aws_kms_alias" "s3" {
  name          = "alias/s3-${var.bucket_name_prefix}"
  target_key_id = aws_kms_key.s3.key_id

  tags = var.tags
}

# ---------------------------------------------------------------------------
# SNS Topic for S3 Event Notifications
# ---------------------------------------------------------------------------

resource "aws_sns_topic" "s3_events" {
  name = "s3-events-${var.bucket_name_prefix}-${random_string.suffix.result}"

  tags = merge(var.tags, {
    Name = "s3-events-topic"
  })
}

resource "aws_sns_topic_policy" "s3_events" {
  arn = aws_sns_topic.s3_events.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowS3MainBucketPublish"
        Effect    = "Allow"
        Principal = {
          Service = "s3.amazonaws.com"
        }
        Action   = "sns:Publish"
        Resource = aws_sns_topic.s3_events.arn
        Condition = {
          ArnLike = {
            "aws:SourceArn" = aws_s3_bucket.main.arn
          }
        }
      },
      {
        Sid       = "AllowS3LogBucketPublish"
        Effect    = "Allow"
        Principal = {
          Service = "s3.amazonaws.com"
        }
        Action   = "sns:Publish"
        Resource = aws_sns_topic.s3_events.arn
        Condition = {
          ArnLike = {
            "aws:SourceArn" = aws_s3_bucket.logs.arn
          }
        }
      }
    ]
  })
}

# ---------------------------------------------------------------------------
# Main S3 Bucket
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "main" {
  bucket        = "${var.bucket_name_prefix}-${random_string.suffix.result}"
  force_destroy = false

  tags = merge(var.tags, {
    Name = "main-bucket"
  })
}

# Versioning
resource "aws_s3_bucket_versioning" "main" {
  bucket = aws_s3_bucket.main.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Server-Side Encryption with Customer-Managed KMS Key
resource "aws_s3_bucket_server_side_encryption_configuration" "main" {
  bucket = aws_s3_bucket.main.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.s3.arn
    }
    bucket_key_enabled = true
  }
}

# Public Access Block – deny all public access
resource "aws_s3_bucket_public_access_block" "main" {
  bucket                  = aws_s3_bucket.main.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Access Logging to the dedicated log bucket
resource "aws_s3_bucket_logging" "main" {
  bucket                    = aws_s3_bucket.main.id
  target_bucket             = aws_s3_bucket.logs.id
  target_prefix             = "access-logs/main/"
  target_grant {
    type = "CanonicalUser"
    uri  = aws_s3_bucket.logs.arn_owner
  }
}

# Event Notifications → SNS
resource "aws_s3_bucket_notification" "main" {
  bucket = aws_s3_bucket.main.id

  sns_topic {
    topics     = [aws_sns_topic.s3_events.arn]
    events     = ["s3:ObjectCreated:*", "s3:ObjectRemoved:*", "s3:ObjectRestore:*"]
    filter_prefix = ""
    filter_suffix = ""
  }
}

# ---------------------------------------------------------------------------
# Log Bucket (dedicated, also secured)
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "logs" {
  bucket        = "${var.bucket_name_prefix}-logs-${random_string.suffix.result}"
  force_destroy = false

  tags = merge(var.tags, {
    Name = "log-bucket"
  })
}

# Versioning
resource "aws_s3_bucket_versioning" "logs" {
  bucket = aws_s3_bucket.logs.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Server-Side Encryption with Customer-Managed KMS Key
resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.s3.arn
    }
    bucket_key_enabled = true
  }
}

# Public Access Block – deny all public access
resource "aws_s3_bucket_public_access_block" "logs" {
  bucket                  = aws_s3_bucket.logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Event Notifications → SNS
resource "aws_s3_bucket_notification" "logs" {
  bucket = aws_s3_bucket.logs.id

  sns_topic {
    topics     = [aws_sns_topic.s3_events.arn]
    events     = ["s3:ObjectCreated:*", "s3:ObjectRemoved:*"]
    filter_prefix = ""
    filter_suffix = ""
  }
}

# ---------------------------------------------------------------------------
# Outputs
# ---------------------------------------------------------------------------

output "main_bucket_name" {
  description = "Name of the main S3 bucket"
  value       = aws_s3_bucket.main.bucket
}

output "main_bucket_arn" {
  description = "ARN of the main S3 bucket"
  value       = aws_s3_bucket.main.arn
}

output "log_bucket_name" {
  description = "Name of the log S3 bucket"
  value       = aws_s3_bucket.logs.bucket
}

output "kms_key_arn" {
  description = "ARN of the customer-managed KMS key"
  value       = aws_kms_key.s3.arn
}

output "sns_topic_arn" {
  description = "ARN of the SNS topic for S3 event notifications"
  value       = aws_sns_topic.s3_events.arn
}