terraform {
  # 1.10+ is needed for S3 native state locking (use_lockfile) in terraform/eks.
  required_version = ">= 1.10.0, < 2.0.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }
}
