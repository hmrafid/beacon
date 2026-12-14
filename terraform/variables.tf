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
  default     = "ap-southeast-2"
}

variable "vpc_id" {
  description = "VPC for the instance. Leave null to use the default VPC."
  type        = string
  default     = null
}

variable "instance_type" {
  description = "EC2 instance size. t3.micro is a small instance and stays within a modest free-plan credit budget."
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

variable "enable_github_deploy" {
  description = "Create the GitHub Actions deploy role. Turn this on for one environment only. The GitHub OIDC provider is account-wide, so a second environment must leave it false."
  type        = bool
  default     = true
}

variable "github_repository" {
  description = "GitHub repository allowed to deploy, as owner/name. Used in documentation. The trust policy matches github_oidc_subject."
  type        = string
  default     = "hmrafid/beacon"
}

variable "github_oidc_subject" {
  description = "OIDC sub claim allowed to assume the deploy role. Repositories created after 15 July 2026 use owner and repository ids, for example repo:hmrafid@61577824/beacon@1493776305:ref:refs/heads/main."
  type        = string
  default     = "repo:hmrafid@61577824/beacon@1493776305:ref:refs/heads/main"
}
