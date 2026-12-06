
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

#########################
# Provider Configuration #
#########################
variable "aws_region" {
  description = "AWS region where resources will be created."
  type        = string
  default     = "us-east-1"
}

provider "aws" {
  region = var.aws_region
}

#########################
# Input Variables       #
#########################
variable "queue_name" {
  description = "Name of the primary SQS queue."
  type        = string
  default     = "my-primary-queue"
}

variable "dlq_name" {
  description = "Name of the dead‑letter SQS queue."
  type        = string
  default     = "my-dead-letter-queue"
}

variable "max_receive_count" {
  description = "Number of receives a message can have before being sent to the DLQ."
  type        = number
  default     = 5
}

variable "tags" {
  description = "Common tags to apply to all resources."
  type        = map(string)
  default = {
    Environment = "dev"
    ManagedBy   = "Terraform"
  }
}

#########################
# KMS Key for Encryption#
#########################
resource "aws_kms_key" "sqs" {
  description             = "KMS key for SQS server‑side encryption"
  deletion_window_in_days = 30
  enable_key_rotation     = true

  # Explicit least‑privilege key policy
  policy = jsonencode({
    Version = "2012-10-17"
    Id      = "key-default-1"
    Statement = [
      {
        Sid       = "AllowRootAccess"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "AllowSQSUse"
        Effect    = "Allow"
        Principal = { Service = "sqs.amazonaws.com" }
        Action    = [
          "kms:GenerateDataKey",
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:ReEncrypt*",
          "kms:DescribeKey"
        ]
        Resource  = "*"
        Condition = {
          StringEquals = {
            "aws:SourceArn" = [
              aws_sqs_queue.primary_queue.arn,
              aws_sqs_queue.dead_letter_queue.arn
            ]
          }
        }
      },
      {
        Sid       = "AllowIAMRoleUse"
        Effect    = "Allow"
        Principal = { AWS = aws_iam_role.sqs_access_role.arn }
        Action    = [
          "kms:GenerateDataKey",
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:ReEncrypt*",
          "kms:DescribeKey"
        ]
        Resource  = "*"
      }
    ]
  })

  tags = var.tags
}

resource "aws_kms_alias" "sqs" {
  name          = "alias/sqs-encryption-key"
  target_key_id = aws_kms_key.sqs.id
}

#########################
# Dead‑Letter Queue      #
#########################
resource "aws_sqs_queue" "dead_letter_queue" {
  name                      = var.dlq_name
  kms_master_key_id         = aws_kms_key.sqs.arn
  message_retention_seconds = 1209600 # 14 days (max)

  tags = merge(var.tags, {
    Name = var.dlq_name
  })
}

#########################
# Primary Queue          #
#########################
resource "aws_sqs_queue" "primary_queue" {
  name                      = var.queue_name
  kms_master_key_id         = aws_kms_key.sqs.arn
  message_retention_seconds = 345600 # 4 days (default)

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dead_letter_queue.arn
    maxReceiveCount     = var.max_receive_count
  })

  tags = merge(var.tags, {
    Name = var.queue_name
  })
}

#########################
# IAM Role & Policy      #
#########################
# Role that can be assumed by AWS services (EC2, ECS, Lambda)
resource "aws_iam_role" "sqs_access_role" {
  name = "sqs-access-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = {
        Service = [
          "ec2.amazonaws.com",
          "ecs-tasks.amazonaws.com",
          "lambda.amazonaws.com"
        ]
      }
      Action = "sts:AssumeRole"
    }]
  })

  tags = var.tags
}

# Least‑privilege policy for the role – only SQS actions on the two queues
resource "aws_iam_policy" "sqs_access_policy" {
  name        = "SQSAccessPolicy"
  description = "Allows send/receive/delete on the primary and dead‑letter queues."

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = [
          "sqs:SendMessage",
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:GetQueueUrl",
          "sqs:ChangeMessageVisibility"
        ]
        Resource = [
          aws_sqs_queue.primary_queue.arn,
          aws_sqs_queue.dead_letter_queue.arn
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "attach_sqs_policy" {
  role       = aws_iam_role.sqs_access_role.name
  policy_arn = aws_iam_policy.sqs_access_policy.arn
}

#########################
# IAM Access Analyzer   #
#########################
resource "aws_accessanalyzer_analyzer" "default" {
  analyzer_name = "sqs-analyzer"
  type          = "ACCOUNT"

  tags = var.tags
}

#########################
# Data Sources           #
#########################
data "aws_caller_identity" "current" {}

#########################
# Outputs                #
#########################
output "primary_queue_url" {
  description = "URL of the primary SQS queue."
  value       = aws_sqs_queue.primary_queue.id
}

output "dead_letter_queue_url" {
  description = "URL of the dead‑letter SQS queue."
  value       = aws_sqs_queue.dead_letter_queue.id
}

output "sqs_kms_key_arn" {
  description = "ARN of the KMS key used for SQS encryption."
  value       = aws_kms_key.sqs.arn
}

output "sqs_access_role_arn" {
  description = "ARN of the IAM role that can interact with the queues."
  value       = aws_iam_role.sqs_access_role.arn
}