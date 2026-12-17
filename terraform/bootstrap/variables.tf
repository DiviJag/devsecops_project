variable "region" {
  description = "AWS Region. The AWS project can only create Regional resources in us-east-2."
  type        = string
  default     = "us-east-2"

  validation {
    condition     = var.region == "us-east-2"
    error_message = "This AWS project can only create Regional resources in us-east-2."
  }
}

variable "aws_profile" {
  description = "AWS CLI profile to use locally. In CI set TF_VAR_aws_profile to an empty string: credentials then come from the environment (GitHub OIDC)."
  type        = string
  default     = "default"
}

variable "project" {
  description = "Short name used as a prefix for resource names and as a tag."
  type        = string
  default     = "devsecops"
}

variable "github_owner" {
  description = "GitHub owner of the repo that may assume the CI role."
  type        = string
  default     = "DiviJag"
}

variable "github_repo" {
  description = "GitHub repo that may assume the CI role."
  type        = string
  default     = "devsecops_project"
}

variable "github_branch" {
  description = "Only workflow runs on this branch can assume the CI role."
  type        = string
  default     = "main"
}

variable "create_github_oidc_provider" {
  description = "Create the GitHub OIDC identity provider. Set to false if the AWS account already has one for token.actions.githubusercontent.com (only one is allowed per account)."
  type        = bool
  default     = true
}

variable "ecr_repositories" {
  description = "Services that get an ECR repository (the 4 pilot services)."
  type        = list(string)
  default     = ["product-catalog", "ad", "cart", "payment"]
}

variable "ecr_keep_last" {
  description = "How many sha-* tagged images to keep per ECR repository."
  type        = number
  default     = 5
}
