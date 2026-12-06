
#########################
# Provider Configuration #
#########################
terraform {
  required_version = ">= 1.5.0"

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

provider "aws" {
  region = var.region
}

#########################
# Variables & Locals    #
#########################
variable "region" {
  description = "AWS region where resources will be created."
  type        = string
  default     = "us-east-1"
}

variable "bucket_name_prefix" {
  description = "Prefix for the primary S3 bucket name."
  type        = string
  default     = "my-secure-bucket"
}

variable "tags" {
  description = "A map of tags to apply to all resources."
  type        = map(string)
  default = {
    Environment = "dev"
    Owner       = "infra-team"
    ManagedBy   = "Terraform"
  }
}

# Random suffix to guarantee global uniqueness
resource "random_pet" "suffix" {
  length    = 2
  separator = "-"
}

locals {
  primary_bucket_name = "${var.bucket_name_prefix}-${random_pet.suffix.id}"
  logging_bucket_name = "${local.primary_bucket_name}-log"
}

#########################
# Supporting Data       #
#########################
data "aws_caller_identity" "current" {}

#########################
# KMS Customer Managed Key #
#########################
resource "aws_kms_key" "s3_cmk" {
  description         = "CMK for encrypting S3 buckets created by Terraform"
  enable_key_rotation = true

  policy = jsonencode({
    Version = "2012-10-17"
    Id      = "key-default-1"
    Statement = [
      {
        Sid       = "Allow administration of the key"
        Effect    = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action    = [
          "kms:*"
        ]
        Resource  = "*"
      },
      {
        Sid       = "Allow S3 to use the key for encryption"
        Effect    = "Allow"
        Principal = {
          Service = "s3.amazonaws.com"
        }
        Action = [
          "kms:GenerateDataKey",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:Encrypt"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
        }
      }
    ]
  })
}

resource "aws_kms_alias" "s3_cmk_alias" {
  name          = "alias/s3-cmk-${random_pet.suffix.id}"
  target_key_id = aws_kms_key.s3_cmk.key_id
}

#########################
# Logging Bucket        #
#########################
resource "aws_s3_bucket" "log_bucket" {
  bucket = local.logging_bucket_name
  acl    = "private"

  versioning {
    enabled = true
  }

  server_side_encryption_configuration {
    rule {
      apply_server_side_encryption_by_default {
        sse_algorithm     = "aws:kms"
        kms_master_key_id = aws_kms_key.s3_cmk.arn
      }
    }
  }

  tags = var.tags
}

resource "aws_s3_bucket_public_access_block" "log_bucket_block" {
  bucket = aws_s3_bucket.log_bucket.id

  block_public_acls       = true
  block_public_policy    = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Policy that allows the primary bucket to write its access logs into the logging bucket
resource "aws_s3_bucket_policy" "log_bucket_policy" {
  bucket = aws_s3_bucket.log_bucket.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowPrimaryBucketLogging"
        Effect    = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.log_bucket.arn}/*"
        Condition = {
          StringEquals = {
            "aws:SourceArn" = aws_s3_bucket.primary_bucket.arn
          },
          Bool = {
            "aws:SecureTransport" = "true"
          }
        }
      }
    ]
  })
}

#########################
# Primary S3 Bucket     #
#########################
resource "aws_s3_bucket" "primary_bucket" {
  bucket = local.primary_bucket_name
  acl    = "private"

  versioning {
    enabled = true
  }

  server_side_encryption_configuration {
    rule {
      apply_server_side_encryption_by_default {
        sse_algorithm     = "aws:kms"
        kms_master_key_id = aws_kms_key.s3_cmk.arn
      }
    }
  }

  logging {
    target_bucket = aws_s3_bucket.log_bucket.id
    target_prefix = "logs/"
  }

  tags = var.tags
}

resource "aws_s3_bucket_public_access_block" "primary_bucket_block" {
  bucket = aws_s3_bucket.primary_bucket.id

  block_public_acls       = true
  block_public_policy    = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Bucket policy – enforce TLS and allow the logging service
resource "aws_s3_bucket_policy" "primary_bucket_policy" {
  bucket = aws_s3_bucket.primary_bucket.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [
          "${aws_s3_bucket.primary_bucket.arn}",
          "${aws_s3_bucket.primary_bucket.arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })
}

#########################
# SNS Topic for Events  #
#########################
resource "aws_sns_topic" "s3_events" {
  name = "s3-object-created-${random_pet.suffix.id}"
  tags = var.tags
}

#########################
# S3 Bucket Notification #
#########################
resource "aws_s3_bucket_notification" "primary_bucket_events" {
  bucket = aws_s3_bucket.primary_bucket.id

  topic {
    events = ["s3:ObjectCreated:*"]
    topic_arn = aws_sns_topic.s3_events.arn
    filter_prefix = ""   # optional – can be left empty to capture all objects
  }

  depends_on = [aws_sns_topic.s3_events]
}

#########################
# Outputs (optional)    #
#########################
output "primary_bucket_name" {
  description = "Name of the primary S3 bucket."
  value       = aws_s3_bucket.primary_bucket.id
}

output "logging_bucket_name" {
  description = "Name of the S3 bucket that stores access logs."
  value       = aws_s3_bucket.log_bucket.id
}

output "sns_topic_arn" {
  description = "ARN of the SNS topic receiving S3 object‑created events."
  value       = aws_sns_topic.s3_events.arn
}