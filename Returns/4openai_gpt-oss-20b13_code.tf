
terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# ------------------------------------------------------------------
# Provider Configuration
# ------------------------------------------------------------------
provider "aws" {
  region = var.aws_region
}

# ------------------------------------------------------------------
# Variables
# ------------------------------------------------------------------
variable "aws_region" {
  description = "AWS region to deploy resources in."
  type        = string
  default     = "us-east-1"
}

variable "bucket_name" {
  description = "Name of the S3 bucket to create."
  type        = string
  default     = "my-secure-bucket-terraform"
}

variable "log_bucket_name" {
  description = "Name of the S3 bucket used for access logs."
  type        = string
  default     = "my-secure-bucket-logs-terraform"
}

variable "sns_topic_name" {
  description = "Name of the SNS topic for bucket event notifications."
  type        = string
  default     = "my-secure-bucket-events"
}

variable "analyzer_name" {
  description = "Name of the IAM Access Analyzer."
  type        = string
  default     = "my-secure-bucket-analyzer"
}

variable "tags" {
  description = "Default tags to apply to all resources."
  type        = map(string)
  default = {
    Environment = "Dev"
    Terraform   = "true"
  }
}

# ------------------------------------------------------------------
# Caller Identity (used for KMS key policy)
# ------------------------------------------------------------------
data "aws_caller_identity" "current" {}

# ------------------------------------------------------------------
# KMS Key for SSE‑KMS
# ------------------------------------------------------------------
resource "aws_kms_key" "s3_key" {
  description = "KMS key for S3 bucket encryption"
  policy      = data.aws_iam_policy_document.kms_key_policy.json
  tags        = var.tags
}

data "aws_iam_policy_document" "kms_key_policy" {
  statement {
    sid       = "AllowS3Use"
    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
    actions   = [
      "kms:GenerateDataKey*",
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ReEncrypt*",
      "kms:DescribeKey"
    ]
    resources = ["*"]
  }

  statement {
    sid       = "AllowRoot"
    principals {
      type        = "AWS"
      identifiers = [data.aws_caller_identity.current.account_id]
    }
    actions   = ["kms:*"]
    resources = ["*"]
  }
}

# ------------------------------------------------------------------
# Log Bucket (for access logs)
# ------------------------------------------------------------------
resource "aws_s3_bucket" "log_bucket" {
  bucket = var.log_bucket_name
  acl    = "log-delivery-write"

  tags = var.tags
}

resource "aws_s3_bucket_logging" "log" {
  bucket        = aws_s3_bucket.log_bucket.id
  target_bucket = aws_s3_bucket.log_bucket.id
  target_prefix = "log/"
}

# Log bucket policy – allow source bucket to write logs
data "aws_iam_policy_document" "log_bucket_policy" {
  statement {
    sid       = "AllowS3LogDelivery"
    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.log_bucket.arn}/log/*"]
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["log-delivery-write"]
    }
  }
}

resource "aws_s3_bucket_policy" "log_bucket_policy" {
  bucket = aws_s3_bucket.log_bucket.id
  policy = data.aws_iam_policy_document.log_bucket_policy.json
}

# ------------------------------------------------------------------
# Main S3 Bucket
# ------------------------------------------------------------------
resource "aws_s3_bucket" "secure_bucket" {
  bucket = var.bucket_name
  acl    = "private"

  tags = var.tags
}

# Enable versioning
resource "aws_s3_bucket_versioning" "versioning" {
  bucket = aws_s3_bucket.secure_bucket.id

  versioning_configuration {
    status = "Enabled"
  }
}

# SSE‑KMS encryption
resource "aws_s3_bucket_server_side_encryption_configuration" "encryption" {
  bucket = aws_s3_bucket.secure_bucket.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.s3_key.arn
    }
  }
}

# Block public access
resource "aws_s3_bucket_public_access_block" "block_public" {
  bucket = aws_s3_bucket.secure_bucket.id

  block_public_acls   = true
  block_public_policy = true
  ignore_public_acls  = true
  restrict_public_buckets = true
}

# SSL‑Only bucket policy
data "aws_iam_policy_document" "ssl_only" {
  statement {
    effect = "Deny"

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    actions   = ["*"]
    resources = [
      aws_s3_bucket.secure_bucket.arn,
      "${aws_s3_bucket.secure_bucket.arn}/*"
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "ssl_only" {
  bucket = aws_s3_bucket.secure_bucket.id
  policy = data.aws_iam_policy_document.ssl_only.json
}

# ------------------------------------------------------------------
# SNS Topic for Event Notifications
# ------------------------------------------------------------------
resource "aws_sns_topic" "bucket_events" {
  name = var.sns_topic_name

  tags = var.tags
}

# ------------------------------------------------------------------
# S3 Bucket Notification (ObjectCreated events)
# ------------------------------------------------------------------
resource "aws_s3_bucket_notification" "bucket_notification" {
  bucket = aws_s3_bucket.secure_bucket.id

  topic {
    topic_arn = aws_sns_topic.bucket_events.arn
    events    = ["s3:ObjectCreated:*"]
  }

  depends_on = [aws_sns_topic.bucket_events]
}

# ------------------------------------------------------------------
# IAM Access Analyzer
# ------------------------------------------------------------------
resource "aws_accessanalyzer_analyzer" "s3_analyzer" {
  name           = var.analyzer_name
  type           = "S3"
  tags           = var.tags
}

# ------------------------------------------------------------------
# Logging for the main bucket (access logs)
# ------------------------------------------------------------------
resource "aws_s3_bucket_logging" "main_bucket_logging" {
  bucket        = aws_s3_bucket.secure_bucket.id
  target_bucket = aws_s3_bucket.log_bucket.id
  target_prefix = "access-logs/"
}