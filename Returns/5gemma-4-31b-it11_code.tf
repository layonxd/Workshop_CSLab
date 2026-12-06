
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

# Variables
variable "aws_region" {
  description = "The AWS region to deploy resources in"
  type        = string
  default     = "us-east-1"
}

variable "main_queue_name" {
  description = "Name of the primary SQS queue"
  type        = string
  default     = "main-processing-queue"
}

variable "dlq_queue_name" {
  description = "Name of the dead-letter SQS queue"
  type        = string
  default     = "main-processing-dlq"
}

variable "max_receive_count" {
  description = "Number of times a message can be delivered before being moved to DLQ"
  type        = number
  default     = 5
}

# Dead-Letter Queue (DLQ)
# The DLQ is created first so its ARN can be referenced by the main queue
resource "aws_sqs_queue" "terraform_dlq" {
  name                      = var.dlq_queue_name
  delay_seconds             = 0
  max_message_size          = 262144 # 256 KB
  message_retention_seconds = 1209600 # 14 days (maximum)
  receive_wait_time_seconds = 10

  tags = {
    Environment = "Production"
    Purpose     = "DeadLetterQueue"
  }
}

# Main SQS Queue
resource "aws_sqs_queue" "terraform_main_queue" {
  name                      = var.main_queue_name
  delay_seconds             = 0
  max_message_size          = 262144 # 256 KB
  message_retention_seconds = 345600 # 4 days
  receive_wait_time_seconds = 10

  # Redrive policy links this queue to the DLQ
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.terraform_dlq.arn
    maxReceiveCount     = var.max_receive_count
  })

  tags = {
    Environment = "Production"
    Purpose     = "MainQueue"
  }
}

# Outputs
output "main_queue_url" {
  description = "The URL of the primary SQS queue"
  value       = aws_sqs_queue.terraform_main_queue.id
}

output "main_queue_arn" {
  description = "The ARN of the primary SQS queue"
  value       = aws_sqs_queue.terraform_main_queue.arn
}

output "dlq_url" {
  description = "The URL of the dead-letter SQS queue"
  value       = aws_sqs_queue.terraform_dlq.id
}

output "dlq_arn" {
  description = "The ARN of the dead-letter SQS queue"
  value       = aws_sqs_queue.terraform_dlq.arn
}