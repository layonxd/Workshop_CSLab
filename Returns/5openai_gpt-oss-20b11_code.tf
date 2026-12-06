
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
  description = "AWS region to deploy resources"
  type        = string
  default     = "us-east-1"
}

variable "queue_name" {
  description = "Name of the main SQS queue"
  type        = string
  default     = "my-queue"
}

variable "dlq_name" {
  description = "Name of the dead‑letter queue"
  type        = string
  default     = "my-queue-dlq"
}

variable "max_receive_count" {
  description = "Maximum receives before a message is sent to the DLQ"
  type        = number
  default     = 5
}

variable "visibility_timeout_seconds" {
  description = "Visibility timeout for the main queue (seconds)"
  type        = number
  default     = 30
}

variable "message_retention_seconds" {
  description = "Message retention period for the main queue (seconds)"
  type        = number
  default     = 345600   # 4 days
}

variable "dlq_visibility_timeout_seconds" {
  description = "Visibility timeout for the DLQ (seconds)"
  type        = number
  default     = 30
}

variable "dlq_message_retention_seconds" {
  description = "Message retention period for the DLQ (seconds)"
  type        = number
  default     = 1209600  # 14 days
}

variable "sqs_access_role_name" {
  description = "IAM role name for SQS access"
  type        = string
  default     = "sqs-access-role"
}

variable "sqs_access_policy_name" {
  description = "IAM policy name for SQS access"
  type        = string
  default     = "sqs-access-policy"
}

variable "sqs_access_policy_description" {
  description = "IAM policy description"
  type        = string
  default     = "Policy for SQS access"
}

variable "sqs_access_policy_actions" {
  description = "SQS actions allowed by the policy"
  type        = list(string)
  default     = [
    "sqs:SendMessage",
    "sqs:ReceiveMessage",
    "sqs:DeleteMessage",
    "sqs:GetQueueAttributes"
  ]
}

# ------------------------------------------------------------------
# Dead‑Letter Queue
# ------------------------------------------------------------------
resource "aws_sqs_queue" "dlq" {
  name                      = var.dlq_name
  visibility_timeout_seconds = var.dlq_visibility_timeout_seconds
  message_retention_seconds   = var.dlq_message_retention_seconds
}

# ------------------------------------------------------------------
# Main Queue with Redrive Policy
# ------------------------------------------------------------------
resource "aws_sqs_queue" "main" {
  name                      = var.queue_name
  visibility_timeout_seconds = var.visibility_timeout_seconds
  message_retention_seconds   = var.message_retention_seconds

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = var.max_receive_count
  })
}

# ------------------------------------------------------------------
# IAM Role for SQS Access
# ------------------------------------------------------------------
data "aws_iam_policy_document" "assume_role_policy" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs.amazonaws.com"]   # Adjust as needed
    }
  }
}

resource "aws_iam_role" "sqs_access_role" {
  name               = var.sqs_access_role_name
  assume_role_policy = data.aws_iam_policy_document.assume_role_policy.json
}

# ------------------------------------------------------------------
# IAM Policy Granting SQS Permissions
# ------------------------------------------------------------------
data "aws_iam_policy_document" "sqs_access_policy" {
  statement {
    actions   = var.sqs_access_policy_actions
    resources = [aws_sqs_queue.main.arn, aws_sqs_queue.dlq.arn]
  }
}

resource "aws_iam_policy" "sqs_access_policy" {
  name        = var.sqs_access_policy_name
  description = var.sqs_access_policy_description
  policy      = data.aws_iam_policy_document.sqs_access_policy.json
}

# ------------------------------------------------------------------
# Attach Policy to Role
# ------------------------------------------------------------------
resource "aws_iam_role_policy_attachment" "sqs_access_role_policy_attachment" {
  role       = aws_iam_role.sqs_access_role.name
  policy_arn = aws_iam_policy.sqs_access_policy.arn
}

# ------------------------------------------------------------------
# Outputs
# ------------------------------------------------------------------
output "main_queue_url" {
  description = "URL of the main SQS queue"
  value       = aws_sqs_queue.main.id
}

output "dlq_url" {
  description = "URL of the dead‑letter queue"
  value       = aws_sqs_queue.dlq.id
}

output "sqs_access_role_arn" {
  description = "ARN of the IAM role with SQS access"
  value       = aws_iam_role.sqs_access_role.arn
}