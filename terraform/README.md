# Terraform: AWS for Phase 4

Two stacks, both in `us-east-2` (the only Region this AWS project can create Regional resources in), using the AWS CLI profile `default`.

| Stack | Creates | Lifetime | Cost |
|---|---|---|---|
| `bootstrap/` | S3 state bucket (versioned, encrypted, TLS-only, native lock files), GitHub OIDC provider, IAM roles `devsecops-github-ecr-push` (CI copies images to ECR) and `devsecops-github-tf-plan` (read-only, CI runs `terraform plan`), 4 ECR repos (`devsecops/<service>`, immutable tags, keep last 5 `sha-*` images) | Kept | Cents per month (S3 and ECR storage) |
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

Bootstrap creates the state bucket, so its very first apply has to run with local state. Its `backend.tf` is switched off for that run, then the state moves into the bucket.

```powershell
cd terraform\bootstrap
Rename-Item backend.tf backend.tf.off        # first run only: local state
terraform init
terraform plan -out bootstrap.tfplan
terraform apply bootstrap.tfplan
terraform output
Rename-Item backend.tf.off backend.tf        # then continue with "Move bootstrap state to S3"
```

If the account already has a GitHub OIDC provider, add `create_github_oidc_provider = false` to `terraform.tfvars`.

### Move bootstrap state to S3 (once)

If you applied bootstrap before `backend.tf` existed (as on 2026-12-17), start here. This moves `terraform.tfstate` from your PC into the bucket, under `bootstrap/terraform.tfstate`, so the CI plan job can read it.

```powershell
cd terraform\bootstrap
git pull
Copy-Item backend.hcl.example backend.hcl    # set bucket = terraform output -raw state_bucket
terraform init -migrate-state -backend-config=backend.hcl   # answer "yes" to copy the state
terraform plan                               # should show only the new devsecops-github-tf-plan role
terraform apply
```

After `init` says the state was copied, the local `terraform.tfstate` is no longer used. Keep it as a backup for a few days, then delete it.

### Repo variables for CI (once)

GitHub > repo > Settings > Secrets and variables > Actions > **Variables** tab > New repository variable. These are not secrets: an ARN alone grants nothing, the role's trust policy decides who can use it.

| Variable | Value (run in `terraform\bootstrap`) | Used by |
|---|---|---|
| `AWS_ECR_ROLE_ARN` | `terraform output -raw github_ecr_push_role_arn` | `.github/workflows/ecr.yml` |
| `AWS_TF_PLAN_ROLE_ARN` | `terraform output -raw github_tf_plan_role_arn` | `.github/workflows/terraform.yml` |
| `TF_STATE_BUCKET` | `terraform output -raw state_bucket` | `.github/workflows/terraform.yml` |

Until they are set, those jobs skip and say so.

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

## CI for Terraform

`.github/workflows/terraform.yml` runs on every PR and push to `main` that touches `terraform/`, `deploy/` or `.github/`. It never applies: apply stays on your PC.

- **validate** (both stacks): `terraform fmt -check`, `init -backend=false`, `validate`, and TFLint with the AWS ruleset (`terraform/.tflint.hcl`). No AWS credentials needed.
- **plan (bootstrap)**: signs in with the read-only `devsecops-github-tf-plan` role through GitHub OIDC and runs `terraform plan -lock=false`. The result ("No changes" or what would change) is in the job summary. Only `bootstrap` is planned: the EKS stack doesn't exist between sessions, so its plan would always be "create everything".
- **checkov**: Checkov 3.4.15 on `terraform/`, the rendered EKS overlay and `.github/workflows/`. Soft-fail for now: results go to the Security tab and never block. Deliberate choices are skipped inline with a reason (`#checkov:skip=...`): no KMS keys or access-log bucket (cost), no cross-region replication (one-Region project), registry modules pinned by version.

## Security scan

The `config` job in `.github/workflows/ci.yml` runs Trivy on `terraform/`, and a CRITICAL finding fails it. Three findings are accepted with inline `trivy:ignore` comments and a reason: public API endpoint (limited to your IP), node egress to the internet and public IPs on nodes (both needed without a NAT gateway). Remaining MEDIUM findings (some control plane log types off, no VPC flow logs) are listed only.
