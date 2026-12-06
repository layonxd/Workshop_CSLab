
#########################
# Provider Configuration #
#########################
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

#########################
# Input Variables       #
#########################
variable "aws_region" {
  description = "AWS region where the SQS queues will be created."
  type        = string
  default     = "us-east-1"
}

variable "primary_queue_name" {
  description = "Name of the primary SQS queue."
  type        = string
  default     = "my-primary-queue"
}

variable "dead_letter_queue_name" {
  description = "Name of the dead‑letter SQS queue."
  type        = string
  default     = "my-dead-letter-queue"
}

variable "max_receive_count" {
  description = "Number of receives a message can have before being moved to the dead‑letter queue."
  type        = number
  default     = 5
}

#########################
# Resources             #
#########################
# Dead‑letter queue (DLQ)
resource "aws_sqs_queue" "dead_letter" {
  name                      = var.dead_letter_queue_name
  message_retention_seconds = 1209600   # 14 days (default max)
  visibility_timeout_seconds = 30
  tags = {
    Environment = "dev"
    ManagedBy   = "Terraform"
  }
}

# Primary queue with redrive policy pointing to the DLQ
resource "aws_sqs_queue" "primary" {
  name                      = var.primary_queue_name
  message_retention_seconds = 1209600   # 14 days
  visibility_timeout_seconds = 30

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dead_letter.arn
    maxReceiveCount     = var.max_receive_count
  })

  tags = {
    Environment = "dev"
    ManagedBy   = "Terraform"
  }
}

#########################
# Outputs               #
#########################
output "primary_queue_url" {
  description = "URL of the primary SQS queue."
  value       = aws_sqs_queue.primary.id
}

output "primary_queue_arn" {
  description = "ARN of the primary SQS queue."
  value       = aws_sqs_queue.primary.arn
}

output "dead_letter_queue_url" {
  description = "URL of the dead‑letter SQS queue."
  value       = aws_sqs_queue.dead_letter.id
}

output "dead_letter_queue_arn" {
  description = "ARN of the dead‑letter SQS queue."
  value       = aws_sqs_queue.dead_letter.arn
}