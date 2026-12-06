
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
# Provider
# ------------------------------------------------------------------
provider "aws" {
  region = var.region
}

# ------------------------------------------------------------------
# Variables
# ------------------------------------------------------------------
variable "region" {
  description = "AWS region to deploy resources"
  type        = string
  default     = "us-east-1"
}

variable "queue_name" {
  description = "Name of the primary SQS queue"
  type        = string
  default     = "my-queue"
}

variable "dlq_name" {
  description = "Name of the dead‑letter SQS queue"
  type        = string
  default     = "my-queue-dlq"
}

variable "tags" {
  description = "Common tags to apply to all resources"
  type        = map(string)
  default     = {}
}

# ------------------------------------------------------------------
# KMS CMK for SQS encryption
# ------------------------------------------------------------------
resource "aws_kms_key" "sqs_key" {
  description             = "CMK used to encrypt SQS queues"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  policy = jsonencode({
    Version = "2012-10-17"
    Id      = "key-default-1"
    Statement = [
      {
        Sid       = "Enable IAM User Permissions"
        Effect    = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid       = "Allow SQS to use the key"
        Effect    = "Allow"
        Principal = {
          Service = "sqs.amazonaws.com"
        }
        Action   = [
          "kms:GenerateDataKey*",
          "kms:Decrypt",
          "kms:Encrypt"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_kms_alias" "sqs_key_alias" {
  name          = "alias/sqs-key"
  target_key_id = aws_kms_key.sqs_key.key_id
}

data "aws_caller_identity" "current" {}

# ------------------------------------------------------------------
# Dead‑Letter Queue
# ------------------------------------------------------------------
resource "aws_sqs_queue" "dlq" {
  name                      = var.dlq_name
  fifo_queue                = false
  message_retention_seconds = 1209600   # 14 days
  visibility_timeout_seconds = 30
  delay_seconds              = 0
  receive_wait_time_seconds  = 0
  maximum_message_size       = 262144
  kms_master_key_id          = aws_kms_key.sqs_key.arn

  tags = merge(var.tags, { Name = var.dlq_name })
}

# ------------------------------------------------------------------
# Primary Queue
# ------------------------------------------------------------------
resource "aws_sqs_queue" "main" {
  name                      = var.queue_name
  fifo_queue                = false
  message_retention_seconds = 345600   # 4 days
  visibility_timeout_seconds = 30
  delay_seconds              = 0
  receive_wait_time_seconds  = 0
  maximum_message_size       = 262144
  kms_master_key_id          = aws_kms_key.sqs_key.arn

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 5
  })

  tags = merge(var.tags, { Name = var.queue_name })
}