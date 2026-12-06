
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

  default_tags {
    tags = {
      Project     = "sqs-dlq"
      ManagedBy   = "terraform"
      Environment = var.environment
    }
  }
}

# ---------------------------------------------------------------------------
# Variables
# ---------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region to deploy resources into"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment label"
  type        = string
  default     = "dev"
}

variable "queue_name_prefix" {
  description = "Prefix for all queue names"
  type        = string
  default     = "app"
}

variable "max_receive_count" {
  description = "Number of times a message can be received before it is sent to the DLQ"
  type        = number
  default     = 3
}

# ---------------------------------------------------------------------------
# Data sources
# ---------------------------------------------------------------------------

data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# IAM Access Analyzer (account-level, IAM scope)
# ---------------------------------------------------------------------------

resource "aws_accessanalyzer_analyzer" "iam" {
  name     = "${var.queue_name_prefix}-iam-analyzer-${var.environment}"
  type     = "ACCOUNT"
  tags = {
    Name = "${var.queue_name_prefix}-iam-analyzer-${var.environment}"
  }
}

# ---------------------------------------------------------------------------
# S3 Bucket – audit / monitoring logs
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "audit_logs" {
  bucket = "${var.queue_name_prefix}-audit-logs-${data.aws_caller_identity.current.account_id}-${var.aws_region}"

  tags = {
    Name = "${var.queue_name_prefix}-audit-logs"
    Role = "audit-logging"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "audit_logs" {
  bucket = aws_s3_bucket.audit_logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "aws:kms"
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_versioning" "audit_logs" {
  bucket = aws_s3_bucket.audit_logs.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "audit_logs" {
  bucket = aws_s3_bucket.audit_logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "audit_logs" {
  bucket = aws_s3_bucket.audit_logs.id

  rule {
    id     = "expire-old-logs"
    status = "Enabled"

    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }

    transition {
      days          = 90
      storage_class = "GLACIER"
    }

    expiration {
      days = 365
    }
  }
}

resource "aws_s3_bucket_notification" "audit_logs" {
  bucket = aws_s3_bucket.audit_logs.id

  queue {
    queue_arn     = aws_sqs_queue.dlq.arn
    events        = ["s3:ObjectCreated:*"]
    filter_prefix = "notifications/"
  }
}

# ---------------------------------------------------------------------------
# Dead-Letter Queue
# ---------------------------------------------------------------------------

resource "aws_sqs_queue" "dlq" {
  name                      = "${var.queue_name_prefix}-dlq"
  message_retention_seconds = 1209600 # 14 days – keep failed messages for inspection
  receive_wait_time_seconds = 0
  sqs_managed_sse_enabled   = true

  tags = {
    Name = "${var.queue_name_prefix}-dlq"
    Role = "dead-letter-queue"
  }
}

# ---------------------------------------------------------------------------
# Main Queue (with redrive policy → DLQ)
# ---------------------------------------------------------------------------

resource "aws_sqs_queue" "main" {
  name                       = "${var.queue_name_prefix}-main"
  message_retention_seconds  = 345600 # 4 days
  receive_wait_time_seconds  = 10     # long polling to reduce empty responses
  visibility_timeout_seconds = 30
  sqs_managed_sse_enabled    = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = var.max_receive_count
  })

  tags = {
    Name = "${var.queue_name_prefix}-main"
    Role = "primary-queue"
  }
}

# ---------------------------------------------------------------------------
# Queue Policies – restrict access to the current AWS account only
# ---------------------------------------------------------------------------

resource "aws_sqs_queue_policy" "main" {
  queue_url = aws_sqs_queue.main.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowSameAccountAccess"
        Effect    = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "sqs:*"
        Resource = aws_sqs_queue.main.arn
      }
    ]
  })
}

resource "aws_sqs_queue_policy" "dlq" {
  queue_url = aws_sqs_queue.dlq.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowSameAccountAccess"
        Effect    = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "sqs:*"
        Resource = aws_sqs_queue.dlq.arn
      },
      {
        Sid       = "AllowRedriveFromMain"
        Effect    = "Allow"
        Principal = {
          Service = "sqs.amazonaws.com"
        }
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.dlq.arn
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = aws_sqs_queue.main.arn
          }
        }
      }
    ]
  })
}

# ---------------------------------------------------------------------------
# Outputs
# ---------------------------------------------------------------------------

output "main_queue_url" {
  description = "URL of the main SQS queue"
  value       = aws_sqs_queue.main.url
}

output "main_queue_arn" {
  description = "ARN of the main SQS queue"
  value       = aws_sqs_queue.main.arn
}

output "dlq_url" {
  description = "URL of the dead-letter queue"
  value       = aws_sqs_queue.dlq.url
}

output "dlq_arn" {
  description = "ARN of the dead-letter queue"
  value       = aws_sqs_queue.dlq.arn
}

output "audit_logs_bucket" {
  description = "Name of the S3 bucket used for audit/monitoring logs"
  value       = aws_s3_bucket.audit_logs.bucket
}

output "iam_access_analyzer_arn" {
  description = "ARN of the IAM Access Analyzer"
  value       = aws_accessanalyzer_analyzer.iam.arn
}