# Read-only role for the Terraform CI workflow (.github/workflows/terraform.yml). It runs
# terraform plan for this bootstrap stack on pull requests and on main, and can't change anything:
# it can read the state and describe the resources this stack manages, nothing more.
# Plans run with -lock=false, so the role needs no write access to the state bucket.
# Pull requests from forks never get an OIDC token, so only branches in this repo can use it.

data "aws_iam_policy_document" "github_tf_plan_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc_host}:sub"
      values = [
        "repo:${var.github_owner}/${var.github_repo}:pull_request",
        "repo:${var.github_owner}/${var.github_repo}:ref:refs/heads/${var.github_branch}",
      ]
    }
  }
}

resource "aws_iam_role" "github_tf_plan" {
  name                 = "${var.project}-github-tf-plan"
  description          = "GitHub Actions (${var.github_owner}/${var.github_repo}) runs read-only terraform plan for bootstrap"
  assume_role_policy   = data.aws_iam_policy_document.github_tf_plan_trust.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "tf_plan_read" {
  #checkov:skip=CKV_AWS_356:Read-only iam:Get*/List* on "*" is needed to refresh the OIDC provider and roles; no write actions
  statement {
    sid     = "ReadStateBucket"
    actions = ["s3:Get*", "s3:List*"]
    resources = [
      aws_s3_bucket.state.arn,
      "${aws_s3_bucket.state.arn}/*",
    ]
  }

  statement {
    sid       = "DescribeProjectEcrRepos"
    actions   = ["ecr:Describe*", "ecr:Get*", "ecr:List*"]
    resources = [for r in aws_ecr_repository.service : r.arn]
  }

  # Refreshing IAM roles, policies and the OIDC provider. IAM read calls don't support
  # narrower resources for every API (e.g. ListOpenIDConnectProviders).
  statement {
    sid       = "ReadIam"
    actions   = ["iam:Get*", "iam:List*"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "tf_plan_read" {
  name   = "tf-plan-read"
  role   = aws_iam_role.github_tf_plan.id
  policy = data.aws_iam_policy_document.tf_plan_read.json
}
