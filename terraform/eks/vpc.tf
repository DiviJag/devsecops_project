# Public subnets only, no NAT gateway (saves about $0.045/hour plus data charges).
# Nodes get public IPs so they can pull images and reach AWS APIs directly. They are still
# not reachable from the internet: the node security group only allows traffic from the
# cluster and from the ALB.

data "aws_availability_zones" "available" {
  #checkov:skip=CKV_AWS_394:Only the first 2 zones are used (slice below), so a new zone doesn't change the VPC
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  name = "${var.project}-eks"
  azs  = slice(data.aws_availability_zones.available.names, 0, 2)
}

# Accepted Trivy finding AWS-0164 (public IP on launch): nodes need a public IP because
# there is no NAT gateway. The ignore sits on the block because the finding is in the module.
#trivy:ignore:AWS-0164
module "vpc" {
  #checkov:skip=CKV_TF_1:Registry module pinned to an exact version; the registry has no commit-hash form
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.9.0"

  name = local.name
  cidr = var.vpc_cidr
  azs  = local.azs

  # Two /20 public subnets (4,091 IPs each). The VPC CNI gives every pod a VPC IP.
  public_subnets = [for i, az in local.azs : cidrsubnet(var.vpc_cidr, 4, i)]

  # Nodes in public subnets need a public IP to reach ECR, EKS and STS without NAT.
  map_public_ip_on_launch = true

  enable_nat_gateway   = false
  enable_vpn_gateway   = false
  enable_dns_hostnames = true
  enable_dns_support   = true

  # Lets the AWS Load Balancer Controller find the subnets for internet-facing ALBs.
  public_subnet_tags = {
    "kubernetes.io/role/elb" = 1
  }
}
