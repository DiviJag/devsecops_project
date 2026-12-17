provider "aws" {
  region  = var.region
  profile = var.aws_profile

  default_tags {
    tags = {
      Project   = var.project
      Stack     = "eks"
      ManagedBy = "terraform"
      # Reminder on every resource: this stack is created and destroyed the same day.
      Lifetime = "destroy-same-day"
    }
  }
}

# Helm talks to the new cluster with a short-lived token from the AWS CLI, so no
# kubeconfig is needed during apply.
provider "helm" {
  kubernetes = {
    host                   = module.eks.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)
    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args = concat(
        ["eks", "get-token", "--cluster-name", module.eks.cluster_name, "--region", var.region],
        var.aws_profile == null ? [] : ["--profile", var.aws_profile],
      )
    }
  }
}
