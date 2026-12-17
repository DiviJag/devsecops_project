# S3 bucket for the Terraform state of terraform/eks (and later stacks).
# Locking uses S3 native lock files (use_lockfile = true), so no DynamoDB table is needed.

locals {
  state_bucket = "${var.project}-tfstate-${data.aws_caller_identity.current.account_id}-${var.region}"
}

resource "aws_s3_bucket" "state" {
  # Accepted Checkov findings for a one-person state bucket (cost and scope, not oversight):
  #checkov:skip=CKV_AWS_18:Access logging needs a second bucket; versioning plus CloudTrail cover who changed state
  #checkov:skip=CKV_AWS_144:Cross-region replication is not possible: this AWS project can only create resources in us-east-2
  #checkov:skip=CKV_AWS_145:SSE-S3 (AES256) instead of a $1/month KMS key; the bucket is private and TLS-only
  #checkov:skip=CKV2_AWS_62:No consumer for S3 event notifications on a state bucket
  bucket = local.state_bucket

  # The state of every other stack lives here. Remove this block on purpose if you ever
  # want to delete the bucket.
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

# SSE-S3 (AES256) instead of a customer-managed KMS key: a KMS key costs $1/month,
# SSE-S3 is free. The bucket is private and TLS-only, so the risk is low.
#trivy:ignore:AWS-0132
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Old state versions are kept 30 days so a bad apply can be rolled back, then deleted.
resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    id     = "expire-old-state-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.state]
}

data "aws_iam_policy_document" "state_tls_only" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.state.arn,
      "${aws_s3_bucket.state.arn}/*",
    ]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = data.aws_iam_policy_document.state_tls_only.json

  depends_on = [aws_s3_bucket_public_access_block.state]
}
