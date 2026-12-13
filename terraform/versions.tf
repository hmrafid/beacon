terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Bucket, region, and lock table come from backend.hcl at init time.
  # See backend.hcl.example. State is not initialized until that bucket exists.
  backend "s3" {
    key     = "beacon/terraform.tfstate"
    encrypt = true
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "beacon"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}
