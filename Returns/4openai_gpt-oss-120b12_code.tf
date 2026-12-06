
#########################
# Provider Configuration #
#########################
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws    = {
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

# Generate a random suffix to guarantee global uniqueness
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
# Logging Bucket        #
#########################
resource "aws_s3_bucket" "log_bucket" {
  bucket = local.logging_bucket_name
  acl    = "private"

  server_side_encryption_configuration {
    rule {
      apply_server_side_encryption_by_default {
        sse_algorithm = "AES256"
      }
    }
  }

  tags = var.tags
}

# Block any public access to the logging bucket
resource "aws_s3_bucket_public_access_block" "log_bucket_block" {
  bucket = aws_s3_bucket.log_bucket.id

  block_public_acls       = true
  block_public_policy    = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Policy that allows the primary bucket to write logs into this bucket
resource "aws_s3_bucket_policy" "log_bucket_policy" {
  bucket = aws_s3_bucket.log_bucket.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowS3Logging"
        Effect    = "Allow"
        Principal = {
          Service = "logging.s3.amazonaws.com"
        }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.log_bucket.arn}/*"
        Condition = {
          StringEquals = {
            "aws:SourceArn" = aws_s3_bucket.primary_bucket.arn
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
        sse_algorithm = "AES256"
      }
    }
  }

  logging {
    target_bucket = aws_s3_bucket.log_bucket.id
    target_prefix = "logs/"
  }

  tags = var.tags
}

# Block any public access to the primary bucket
resource "aws_s3_bucket_public_access_block" "primary_bucket_block" {
  bucket = aws_s3_bucket.primary_bucket.id

  block_public_acls       = true
  block_public_policy    = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}