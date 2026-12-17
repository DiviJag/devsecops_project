locals {
  # "" means "use the environment's credentials" (CI); the provider wants null for that.
  aws_profile = var.aws_profile == "" ? null : var.aws_profile
}

provider "aws" {
  region  = var.region
  profile = local.aws_profile

  default_tags {
    tags = {
      Project   = var.project
      Stack     = "bootstrap"
      ManagedBy = "terraform"
      Repo      = "${var.github_owner}/${var.github_repo}"
    }
  }
}

data "aws_caller_identity" "current" {}
