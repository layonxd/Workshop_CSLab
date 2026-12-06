
terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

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
# Dead‑Letter Queue
# ------------------------------------------------------------------
resource "aws_sqs_queue" "dlq" {
  name                      = var.dlq_name
  fifo_queue                = false
  content_based_deduplication = false
  message_retention_seconds = 1209600   # 14 days
  visibility_timeout_seconds = 30
  delay_seconds              = 0
  receive_wait_time_seconds  = 0
  maximum_message_size       = 262144
  kms_master_key_id          = "alias/aws/sqs"

  tags = merge(var.tags, { Name = var.dlq_name })
}

# ------------------------------------------------------------------
# Primary Queue
# ------------------------------------------------------------------
resource "aws_sqs_queue" "main" {
  name                      = var.queue_name
  fifo_queue                = false
  content_based_deduplication = false
  message_retention_seconds = 345600   # 4 days
  visibility_timeout_seconds = 30
  delay_seconds              = 0
  receive_wait_time_seconds  = 0
  maximum_message_size       = 262144
  kms_master_key_id          = "alias/aws/sqs"

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 5
  })

  tags = merge(var.tags, { Name = var.queue_name })
}