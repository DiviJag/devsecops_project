variable "region" {
  description = "AWS Region. The AWS project can only create Regional resources in us-east-2."
  type        = string
  default     = "us-east-2"

  validation {
    condition     = var.region == "us-east-2"
    error_message = "This AWS project can only create Regional resources in us-east-2."
  }
}

variable "aws_profile" {
  description = "AWS CLI profile to use locally. In CI set TF_VAR_aws_profile to an empty string: credentials then come from the environment (GitHub OIDC)."
  type        = string
  default     = "default"
}

variable "project" {
  description = "Short name used as a prefix for resource names and as a tag."
  type        = string
  default     = "devsecops"
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version. 1.37 is the newest in standard support (until 2027-12-01)."
  type        = string
  default     = "1.37"
}

variable "admin_cidrs" {
  description = "CIDRs allowed to reach the public Kubernetes API endpoint, e.g. [\"203.0.113.7/32\"] for your home IP (https://checkip.amazonaws.com)."
  type        = list(string)

  validation {
    condition     = length(var.admin_cidrs) > 0 && !contains(var.admin_cidrs, "0.0.0.0/0")
    error_message = "Give at least one CIDR, and not 0.0.0.0/0: the API endpoint should only be open to your own IP."
  }
}

variable "vpc_cidr" {
  description = "CIDR of the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "node_instance_types" {
  description = "Spot instance types for the node group. Several similar types make a spot shortage less likely. 2 vCPU / 8 GiB each."
  type        = list(string)
  default     = ["t3.large", "t3a.large", "m5.large", "m5a.large"]
}

variable "node_desired_size" {
  description = "Number of nodes to start with. 2 x 8 GiB fits the 4 pilot services, flagd, valkey, Argo CD and the ALB controller."
  type        = number
  default     = 2
}

variable "node_max_size" {
  type    = number
  default = 3
}

variable "install_alb_controller" {
  description = "Install the AWS Load Balancer Controller with Helm (needed for the Ingress to get an ALB)."
  type        = bool
  default     = true
}

variable "alb_controller_chart_version" {
  description = "aws-load-balancer-controller Helm chart version (chart 3.8.0 = controller v3.8.0)."
  type        = string
  default     = "3.8.0"
}
