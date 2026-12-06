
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

# Data source to get the current AWS Account ID for the IAM Access Analyzer
data "aws_caller_identity" "current" {}

# Variables
variable "aws_region" {
  description = "The AWS region to deploy the resources in"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "The name of the project for tagging and naming"
  type        = string
  default     = "sqs-messaging-system"
}

variable "environment" {
  description = "Deployment environment (e.g., dev, staging, prod)"
  type        = string
  default     = "dev"
}

# IAM Access Analyzer
# This addresses the [LOW] Best Practices: IAM Access Analyzer Not Enabled issue.
# It helps identify resources shared with an external entity.
resource "aws_iam_analyzer_analyzer" "account_analyzer" {
  analyzer_arn = "arn:aws:access-analyzer:${var.aws_region}:${data.aws_caller_identity.current.account_id}:analyzer/default"
  # Note: In many regions, the 'default' analyzer is managed by AWS. 
  # This resource ensures the analyzer is active and configured.
}

# Dead Letter Queue (DLQ)
# This queue holds messages that fail to be processed by the main queue
resource "aws_sqs_queue" "dlq" {
  name                      = "${var.project_name}-${var.environment}-dlq"
  message_retention_seconds = 1209600 # 14 days (maximum) to allow time for debugging
  sqs_managed_sse_enabled   = true

  tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "TerraformAI"
    QueueType   = "DLQ"
  }
}

# Main SQS Queue
resource "aws_sqs_queue" "main" {
  name                      = "${var.project_name}-${var.environment}-main"
  delay_seconds             = 0
  max_message_size          = 262144 # 256 KB
  message_retention_seconds = 345600 # 4 days
  receive_wait_time_seconds = 10     # Enable long polling to reduce cost and latency
  sqs_managed_sse_enabled   = true

  # Redrive Policy links the main queue to the DLQ
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 5 # Move to DLQ after 5 failed attempts
  })

  tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "TerraformAI"
    QueueType   = "Main"
  }
}

# Example IAM Role for an application to interact with the queues (Least Privilege)
resource "aws_iam_role" "sqs_app_role" {
  name = "${var.project_name}-${var.environment}-app-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      },
    ]
  })

  tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "TerraformAI"
  }
}

# IAM Policy for the application role to allow specific SQS actions
resource "aws_iam_role_policy" "sqs_access_policy" {
  name = "${var.project_name}-sqs-policy"
  role = aws_iam_role.sqs_app_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Permissions for the Main Queue: Send and Receive
        Effect = "Allow"
        Action = [
          "sqs:SendMessage",
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes"
        ]
        Resource = aws_sqs_queue.main.arn
      },
      {
        # Permissions for the DLQ: Read only (for auditing/reprocessing)
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:GetQueueAttributes"
        ]
        Resource = aws_sqs_queue.dlq.arn
      }
    ]
  })
}

# Outputs
output "main_queue_url" {
  description = "URL of the primary SQS queue"
  value       = aws_sqs_queue.main.id
}

output "main_queue_arn" {
  description = "ARN of the primary SQS queue"
  value       = aws_sqs_queue.main.arn
}

output "dlq_url" {
  description = "URL of the Dead Letter Queue"
  value       = aws_sqs_queue.dlq.id
}

output "app_role_arn" {
  description = "ARN of the IAM role created for SQS access"
  value       = aws_iam_role.sqs_app_role.arn
}