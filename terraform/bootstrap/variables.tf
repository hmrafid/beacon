variable "aws_region" {
  description = "Region for the state bucket and lock table."
  type        = string
  default     = "ap-southeast-2"
}

variable "state_bucket_name" {
  description = "Globally unique S3 bucket name for Terraform state."
  type        = string
}

variable "lock_table_name" {
  description = "DynamoDB table that locks state during apply."
  type        = string
  default     = "beacon-terraform-locks"
}
