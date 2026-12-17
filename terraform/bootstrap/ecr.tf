# One ECR repository per pilot service. Phase 4 copies the digest that CI already scanned,
# signed and pushed to GHCR into these repos; nothing is rebuilt.

resource "aws_ecr_repository" "service" {
  #checkov:skip=CKV_AWS_136:AES256 (free) instead of a $1/month KMS key per repo; images are public-source and signed
  for_each = toset(var.ecr_repositories)

  name = "${var.project}/${each.key}"

  # A tag such as sha-abc1234 can never be moved to other content.
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true # basic scanning, free
  }

  # AES256 (free) instead of a customer-managed KMS key ($1/month).
  encryption_configuration {
    encryption_type = "AES256"
  }

  # Lets terraform destroy remove a repo that still holds images.
  force_delete = true
}

# Keep the newest N sha-* images. Untagged images are left alone on purpose: Cosign
# signatures and SBOM attestations are stored as untagged referrers of the image.
resource "aws_ecr_lifecycle_policy" "service" {
  for_each   = aws_ecr_repository.service
  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the last ${var.ecr_keep_last} sha-* images"
      selection = {
        tagStatus     = "tagged"
        tagPrefixList = ["sha-"]
        countType     = "imageCountMoreThan"
        countNumber   = var.ecr_keep_last
      }
      action = { type = "expire" }
    }]
  })
}
