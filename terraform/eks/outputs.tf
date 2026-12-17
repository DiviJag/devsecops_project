output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "vpc_id" {
  value = module.vpc.vpc_id
}

output "configure_kubectl" {
  description = "Run this to point kubectl at the cluster."
  value = join(" ", compact([
    "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}",
    local.aws_profile == null ? "" : "--profile ${local.aws_profile}",
  ]))
}
