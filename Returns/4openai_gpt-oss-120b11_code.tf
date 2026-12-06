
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
  }
}

provider "aws" {
  region = var.aws_region
}

#################
# Input Variables #
#################
variable "aws_region" {
  description = "AWS region where resources will be created."
  type        = string
  default     = "us-east-1"
}

variable "bucket_name" {
  description = "Name of the S3 bucket. Must be globally unique."
  type        = string
  default     = "my-terraform-versioned-bucket-${random_id.bucket_suffix.hex}"
}

########################
# Random ID for Uniqueness #
########################
resource "random_id" "bucket_suffix" {
  byte_length = 4
}

########################
# S3 Bucket Definition #
########################
resource "aws_s3_bucket" "versioned_bucket" {
  bucket = var.bucket_name

  # Enable versioning
  versioning {
    enabled = true
  }

  # Optional: block all public access
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true

  tags = {
    ManagedBy = "Terraform"
    Environment = "dev"
  }
}

########################
# Bucket Policy (optional) #
########################
resource "aws_s3_bucket_policy" "bucket_policy" {
  bucket = aws_s3_bucket.versioned_bucket.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowOwnerFullControl"
        Effect    = "Allow"
        Principal = {
          AWS = "*"
        }
        Action    = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket",
          "s3:GetObjectVersion",
          "s3:DeleteObjectVersion"
        ]
        Resource = [
          "${aws_s3_bucket.versioned_bucket.arn}",
          "${aws_s3_bucket.versioned_bucket.arn}/*"
        ]
        Condition = {
          StringEquals = {
            "aws:PrincipalArn" = aws_iam_role.s3_bucket_access_role.arn
          }
        }
      }
    ]
  })
}

########################################
# IAM Role for Accessing the S3 Bucket #
########################################
resource "aws_iam_role" "s3_bucket_access_role" {
  name = "s3_bucket_access_role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_policy" "s3_bucket_access_policy" {
  name        = "S3BucketAccessPolicy"
  description = "Policy granting full access to the versioned bucket."

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = [
          "s3:ListBucket",
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:GetObjectVersion",
          "s3:DeleteObjectVersion"
        ]
        Resource = [
          aws_s3_bucket.versioned_bucket.arn,
          "${aws_s3_bucket.versioned_bucket.arn}/*"
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "attach_bucket_policy" {
  role       = aws_iam_role.s3_bucket_access_role.name
  policy_arn = aws_iam_policy.s3_bucket_access_policy.arn
}

#################
# Output Values #
#################
output "bucket_name" {
  description = "The name of the created S3 bucket."
  value       = aws_s3_bucket.versioned_bucket.id
}

output "bucket_arn" {
  description = "The ARN of the created S3 bucket."
  value       = aws_s3_bucket.versioned_bucket.arn
}

output "iam_role_arn" {
  description = "ARN of the IAM role that can access the bucket."
  value       = aws_iam_role.s3_bucket_access_role.arn
}