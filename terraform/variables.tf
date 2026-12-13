variable "environment" {
  description = "Which copy of the stack this is. Use a separate state file for each value."
  type        = string

  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment must be staging or production."
  }
}

variable "aws_region" {
  description = "AWS region for this stack."
  type        = string
  default     = "us-east-1"
}

variable "vpc_id" {
  description = "VPC for the instance. Leave null to use the default VPC."
  type        = string
  default     = null
}

variable "instance_type" {
  description = "EC2 instance size. t3.micro fits the AWS free tier in us-east-1."
  type        = string
  default     = "t3.micro"
}

variable "container_image" {
  description = "Image to run. Prefer the immutable ghcr.io/hmrafid/beacon:sha-<commit> tag."
  type        = string
  default     = "ghcr.io/hmrafid/beacon:0.1.0"
}

variable "allowed_cidrs" {
  description = "CIDR blocks allowed to reach the application port."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "log_retention_days" {
  description = "How long CloudWatch keeps container logs."
  type        = number
  default     = 14
}
