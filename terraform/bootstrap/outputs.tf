output "account_id" {
  value = data.aws_caller_identity.current.account_id
}

output "state_bucket" {
  description = "Put this in terraform/eks/backend.hcl as bucket."
  value       = aws_s3_bucket.state.bucket
}

output "github_ecr_push_role_arn" {
  description = "Set as the repo variable AWS_ECR_ROLE_ARN for .github/workflows/ecr.yml."
  value       = aws_iam_role.github_ecr_push.arn
}

output "ecr_repository_urls" {
  value = { for k, r in aws_ecr_repository.service : k => r.repository_url }
}

output "github_tf_plan_role_arn" {
  description = "Set as the repo variable AWS_TF_PLAN_ROLE_ARN for .github/workflows/terraform.yml."
  value       = aws_iam_role.github_tf_plan.arn
}
