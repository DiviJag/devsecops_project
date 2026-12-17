# Terraform: AWS for Phase 4

Two stacks, both in `us-east-2` (the only Region this AWS project can create Regional resources in), using the AWS CLI profile `default`.

| Stack | Creates | Lifetime | Cost |
|---|---|---|---|
| `bootstrap/` | S3 state bucket (versioned, encrypted, TLS-only, native lock files), GitHub OIDC provider, IAM role `devsecops-github-ecr-push`, 4 ECR repos (`devsecops/<service>`, immutable tags, keep last 5 `sha-*` images) | Kept | Cents per month (S3 and ECR storage) |
| `eks/` | VPC with 2 public subnets and no NAT gateway, EKS 1.37 cluster, managed node group of 2 spot nodes (t3.large class), AWS Load Balancer Controller through Pod Identity | **Created and destroyed the same day** | About $0.20 to $0.25 per hour |

Versions are pinned: Terraform `>= 1.10`, AWS provider `~> 6.75`, Helm provider `~> 3.3`, modules `vpc 6.9.0`, `eks 21.30.2`, `eks-pod-identity 2.12.0`, Load Balancer Controller chart `3.8.0`. Commit the `.terraform.lock.hcl` that the first `terraform init` writes in each folder.

## Cost of one EKS session (approximate, us-east-2)

| Item | Per hour |
|---|---|
| EKS control plane (standard support; `upgrade_policy` is `STANDARD`, so never the $0.60 extended rate) | $0.10 |
| 2 spot nodes, t3.large class (check spot prices on the day) | about $0.06 |
| ALB, once an Ingress exists | about $0.03 |
| Public IPv4 addresses (2 nodes + ALB), $0.005 each | about $0.02 |
| 2 x 20 GB gp3 root volumes, KMS key for Secrets, control plane logs (1-day retention) | under $0.01 |
| **Total** | **about $0.20 to $0.25** |

A 4-hour session is about $1. A cluster left running is about $5 a day and breaks the $3/day budget, so destroy it before you stop. No NAT gateway saves about $0.045 per hour plus data charges.

## Before the first run

- Terraform 1.10 or newer, AWS CLI v2, kubectl and Helm on the PC.
- Sign in: `aws login --profile default`. If Terraform can't find those credentials, load them into the shell first:
  `aws configure export-credentials --profile default --format powershell | Invoke-Expression`
- The AWS project uses the new AWS experience. If it refuses to create the IAM OIDC provider or role, that is a project permission, not a Terraform bug: check AWS Settings, or tell Claude the exact error.

## 1. Bootstrap (once)

```powershell
cd terraform\bootstrap
terraform init
terraform plan -out bootstrap.tfplan
terraform apply bootstrap.tfplan
terraform output
```

If the account already has a GitHub OIDC provider, add `create_github_oidc_provider = false` to `terraform.tfvars`.

Bootstrap keeps its own state locally in `terraform\bootstrap\terraform.tfstate` (git-ignored) because it creates the bucket. Keep a copy somewhere safe.

## 2. EKS session (create and destroy the same day)

```powershell
cd terraform\eks
Copy-Item backend.hcl.example backend.hcl            # set bucket = output state_bucket from step 1
Copy-Item terraform.tfvars.example terraform.tfvars  # set admin_cidrs to your IP/32 (https://checkip.amazonaws.com)
terraform init -backend-config=backend.hcl
terraform plan -out eks.tfplan
terraform apply eks.tfplan                            # about 15 minutes
terraform output -raw configure_kubectl | Invoke-Expression
kubectl get nodes
```

The public API endpoint only accepts `admin_cidrs`. If your home IP changes, update `terraform.tfvars` and apply again.

## 3. Tear down and verify

Follow "Tear down and verify" in [`deploy/README.md`](../deploy/README.md) (Run on EKS, step 7). In short: delete the `ecommerce-eks` Argo CD app, then the `shop` Ingress, wait until the ALB is gone, run `terraform destroy` in `terraform\eks`, then check the console list there. Deleting the Ingress first matters: a leftover ALB and its security groups block the VPC from being destroyed.

If `terraform destroy` prompts for `admin_cidrs`, `terraform.tfvars` is missing; any valid value works for a destroy: type `["203.0.113.7/32"]` at the prompt, or copy `terraform.tfvars.example` to `terraform.tfvars` first. If it says **0 to destroy**, the folder isn't connected to the S3 state: stop and run `terraform init -backend-config=backend.hcl` first.

## Security scan

The `config` job in `.github/workflows/ci.yml` runs Trivy on `terraform/`, and a CRITICAL finding fails it. Three findings are accepted with inline `trivy:ignore` comments and a reason: public API endpoint (limited to your IP), node egress to the internet and public IPs on nodes (both needed without a NAT gateway). Remaining MEDIUM findings (some control plane log types off, no VPC flow logs) are listed only.
