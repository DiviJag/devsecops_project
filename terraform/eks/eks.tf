# Accepted Trivy findings (they come from inside the module, so the ignores sit on the block):
# AWS-0040 public API endpoint: needed for kubectl and Helm from your PC without a VPN or
#   bastion. It is limited to admin_cidrs (your IP) and the cluster lives for one day.
# AWS-0104 node egress to 0.0.0.0/0: with no NAT gateway, nodes reach ECR, GHCR, EKS and STS
#   over the internet directly. Ingress to the nodes stays closed.
#trivy:ignore:AWS-0040
#trivy:ignore:AWS-0104
module "eks" {
  #checkov:skip=CKV_TF_1:Registry module pinned to an exact version; the registry has no commit-hash form
  source  = "terraform-aws-modules/eks/aws"
  version = "21.30.2"

  name               = local.name
  kubernetes_version = var.kubernetes_version

  # STANDARD: never pay for extended support ($0.60/hour instead of $0.10). The stack is
  # destroyed the same day, so this only matters if it is forgotten.
  upgrade_policy = {
    support_type = "STANDARD"
  }

  # Public endpoint so kubectl and Helm work from your PC, but only from admin_cidrs.
  # Nodes use the private endpoint inside the VPC.
  endpoint_public_access       = true
  endpoint_public_access_cidrs = var.admin_cidrs
  endpoint_private_access      = true

  # Access entries (not the aws-auth ConfigMap). Whoever runs terraform apply becomes
  # cluster admin.
  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = true

  # Control plane logs, kept 1 day: enough to look at during the session, close to free.
  enabled_log_types                      = ["api", "audit", "authenticator"]
  cloudwatch_log_group_retention_in_days = 1

  # Kubernetes Secrets are encrypted with a KMS key the module creates (about $1/month,
  # prorated, so cents for one session). 7 days is the shortest deletion window.
  kms_key_deletion_window_in_days = 7

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.public_subnets

  addons = {
    vpc-cni = {
      before_compute = true
    }
    eks-pod-identity-agent = {
      before_compute = true
    }
    kube-proxy = {}
    coredns    = {}
  }

  eks_managed_node_groups = {
    spot = {
      ami_type       = "AL2023_x86_64_STANDARD"
      capacity_type  = "SPOT"
      instance_types = var.node_instance_types

      min_size     = 1
      max_size     = var.node_max_size
      desired_size = var.node_desired_size

      labels = {
        lifecycle = "spot"
      }
    }
  }
}
