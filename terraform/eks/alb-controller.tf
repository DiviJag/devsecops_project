# AWS Load Balancer Controller: turns the shop's Ingress into an internet-facing ALB.
# It gets AWS permissions through EKS Pod Identity (no IRSA annotations, no stored keys).
#
# Before terraform destroy, delete every Ingress (or the Argo CD Application) first and wait
# for the ALB to go away. Otherwise the controller is removed before it can delete the ALB,
# and the leftover ALB and security groups block the VPC from being destroyed.

module "alb_controller_pod_identity" {
  #checkov:skip=CKV_TF_1:Registry module pinned to an exact version; the registry has no commit-hash form
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "2.12.0"
  count   = var.install_alb_controller ? 1 : 0

  name = "${local.name}-aws-lb-controller"

  attach_aws_lb_controller_policy = true

  associations = {
    controller = {
      cluster_name    = module.eks.cluster_name
      namespace       = "kube-system"
      service_account = "aws-load-balancer-controller"
    }
  }
}

resource "helm_release" "alb_controller" {
  count = var.install_alb_controller ? 1 : 0

  name       = "aws-load-balancer-controller"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = var.alb_controller_chart_version

  wait    = true
  timeout = 600

  values = [yamlencode({
    clusterName  = module.eks.cluster_name
    region       = var.region
    vpcId        = module.vpc.vpc_id
    replicaCount = 1 # one replica is enough for a one-day session
    serviceAccount = {
      create = true
      name   = "aws-load-balancer-controller"
    }
  })]

  # Needs nodes to run on and the Pod Identity association to exist before the pod starts.
  depends_on = [
    module.eks,
    module.alb_controller_pod_identity,
  ]
}
