# State lives in the bucket that terraform/bootstrap creates. Locking uses an S3 lock file
# (use_lockfile), so there is no DynamoDB table. The bucket name contains the account id, so it
# is passed at init time:  terraform init -backend-config=backend.hcl
terraform {
  backend "s3" {
    key          = "eks/terraform.tfstate"
    region       = "us-east-2"
    encrypt      = true
    use_lockfile = true
  }
}
