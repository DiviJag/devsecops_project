# Bootstrap creates the state bucket, so its very first apply runs with local state. After that
# its state moves into the same bucket (key bootstrap/terraform.tfstate), so the Terraform CI
# workflow can run terraform plan against it. Steps: terraform/README.md, "Move bootstrap state
# to S3". The bucket name contains the account id, so it is passed at init time:
#   terraform init -backend-config=backend.hcl
terraform {
  backend "s3" {
    key          = "bootstrap/terraform.tfstate"
    region       = "us-east-2"
    encrypt      = true
    use_lockfile = true
  }
}
