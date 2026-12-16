output "account_id" {
  value = data.aws_caller_identity.current.account_id
}

output "state_bucket" {
  description = "Put this in terraform/eks/backend.hcl as bucket."
  value       = aws_s3_bucket.state.bucket
}

output "github_ecr_push_role_arn" {
  description = "Role for aws-actions/configure-aws-credentials (role-to-assume) in the workflow that copies images to ECR."
  value       = aws_iam_role.github_ecr_push.arn
}

output "ecr_repository_urls" {
  value = { for k, r in aws_ecr_repository.service : k => r.repository_url }
}
