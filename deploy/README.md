# Deploy the shop to kind and EKS with Argo CD

This folder holds the Kubernetes setup for Phase 3 (kind) and Phase 4 (EKS) of the DevSecOps plan.

```
deploy/
  kustomize/
    base/                 # 4 pilot services (no image tags), flagd, valkey-cart, and the
                          # storefront: 9 upstream 2.1.3 services pinned by digest
    overlays/kind/        # namespace "ecommerce", GHCR pull secret, pilot image digests
    overlays/eks/         # overlays/kind + an ALB Ingress (same digests on both clusters)
  argocd/
    project.yaml          # Argo CD project: only this repo, only the ecommerce namespace
    application.yaml      # Argo CD app on kind: syncs overlays/kind from main
    application-eks.yaml  # Argo CD app on EKS: syncs overlays/eks from main
```

How a change reaches the cluster (build once, promote the same image):

1. You merge a code change to `main`. The `ci` workflow builds the image once, scans it with Trivy, generates its SBOM with Syft, pushes that same image as `ghcr.io/divijag/<service>:sha-<7 chars>`, signs its digest (`sha256:...`) with Cosign keyless, and attaches the SBOM as a signed attestation.
2. The `promote` workflow verifies the signature and the SBOM attestation (they must come from `ci.yml` on `main`), then opens a PR that pins `overlays/kind/kustomization.yaml` to that digest. Pods get `image: ghcr.io/divijag/<service>:sha-xxxxxxx@sha256:...`; the kubelet pulls by digest and the tag is only a label.
3. You merge that PR. Argo CD sees the new commit (it checks every 3 minutes) and rolls out exactly the image that was scanned and signed.

To check an image yourself (needs [cosign](https://docs.sigstore.dev/cosign/system_config/installation/)):

```powershell
cosign verify ghcr.io/divijag/cart@sha256:<digest> `
  --certificate-identity "https://github.com/DiviJag/devsecops_project/.github/workflows/ci.yml@refs/heads/main" `
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com"
```

Why a digest: a tag can be pushed again to point at different content; a digest is a hash of the image itself, so it can't. The image is never rebuilt between scan and deploy.

The web shop runs on both clusters. The 4 pilots come from this repo's CI; the 9 storefront services (frontend, frontend-proxy, checkout, currency, email, quote, recommendation, shipping, image-provider) are upstream `ghcr.io/open-telemetry/demo:2.1.3-*` images pinned by digest, because CI doesn't build them yet. Telemetry (collector, Jaeger, Grafana), Kafka and the load generator are left out.

## One-time setup on Windows

Run these in PowerShell. Replace the parts in `<angle brackets>`.

### 1. Install the tools

```powershell
winget install -e --id Docker.DockerDesktop
winget install -e --id Kubernetes.kind
winget install -e --id Kubernetes.kubectl
```

Start Docker Desktop and wait until it says "Engine running". Open a new PowerShell window so the new commands are on your PATH, then check:

```powershell
docker version
kind version
kubectl version --client
```

### 2. Create the cluster

```powershell
kind create cluster --name ecommerce
kubectl get nodes
```

The node should show `Ready` within a minute.

### 3. Install Argo CD

```powershell
kubectl create namespace argocd
kubectl apply -n argocd --server-side -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.7/manifests/install.yaml
kubectl -n argocd rollout status deploy/argocd-server
```

### 4. Create two GitHub tokens

Both repos and packages are private, so the cluster needs to log in to GitHub twice.

- **Repo token (for Argo CD to read the manifests).** GitHub > Settings > Developer settings > Personal access tokens > Fine-grained tokens > Generate. Repository access: only `DiviJag/devsecops_project`. Permissions: Contents = Read-only. Set an expiry (for example 30 days).
- **Package token (for pods to pull images).** GitHub > Settings > Developer settings > Personal access tokens > Tokens (classic) > Generate. Scope: only `read:packages`. GHCR does not accept fine-grained tokens for pulls.

Don't paste either token into a file in the repo.

### 5. Give the tokens to the cluster

```powershell
# Argo CD reads the repo with the repo token
kubectl -n argocd create secret generic repo-devsecops-project `
  --from-literal=type=git `
  --from-literal=url=https://github.com/DiviJag/devsecops_project.git `
  --from-literal=username=DiviJag `
  --from-literal=password=<repo token>
kubectl -n argocd label secret repo-devsecops-project argocd.argoproj.io/secret-type=repository

# Pods pull from GHCR with the package token
kubectl create namespace ecommerce
kubectl -n ecommerce create secret docker-registry ghcr-pull `
  --docker-server=ghcr.io `
  --docker-username=DiviJag `
  --docker-password=<package token>
```

### 6. Create the Argo CD app

This needs the `deploy/` folder on `main`, so do it after the Phase 3 PR is merged. From the repo folder:

```powershell
git pull
kubectl apply -f deploy/argocd/project.yaml -f deploy/argocd/application.yaml
```

### 7. Watch it deploy

```powershell
kubectl -n ecommerce get pods -w
```

Press Ctrl+C once all 15 pods are `Running` and `1/1` ready: the 4 pilots, flagd, valkey-cart and the 9 storefront services. They start up to a minute apart; cart and checkout may restart once while their dependencies start.

Useful checks:

```powershell
kubectl -n ecommerce logs deploy/product-catalog   # should say "Loaded N products"
kubectl -n ecommerce describe pod -l app.kubernetes.io/name=cart   # events, if a pod is stuck
```

`ImagePullBackOff` means the `ghcr-pull` secret is missing or the package token is wrong. Fix the secret, then `kubectl -n ecommerce delete pod --all` to retry.

The services log errors about `otel-collector`: there is no collector in this cluster yet. That's expected and harmless.

### 8. Open the shop

```powershell
# keep this running, then browse to http://localhost:8081
kubectl -n ecommerce port-forward svc/frontend-proxy 8081:8080
```

Browse a product, add it to the cart and place an order: that exercises all 13 services.

### 9. Open the Argo CD UI

```powershell
# admin password
$p = kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}"
[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p))

# keep this running, then browse to https://localhost:8080 (accept the certificate warning)
kubectl -n argocd port-forward svc/argocd-server 8080:443
```

If you use Command Prompt (cmd) instead of PowerShell, get the password this way:

```bat
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" > pw.b64
certutil -decode pw.b64 pw.txt && type pw.txt && del pw.b64 pw.txt
```

Log in as `admin`. The `ecommerce-kind` app should be Synced and Healthy.

### 10. Let CI open tag-bump PRs

In the repo on GitHub: Settings > Actions > General > Workflow permissions > tick "Allow GitHub Actions to create and approve pull requests" > Save.

After that, every push to `main` that builds new images opens a PR titled `deploy(kind): promote ...` with a table of the new digests. PRs opened by GitHub Actions don't run other workflows, so the PR shows no checks; it only changes tags.

## Run on EKS (Phase 4)

Create the cluster first with `terraform/eks` (see `terraform/README.md`); it also installs the AWS Load Balancer Controller. A cluster costs about $0.20 to $0.25 an hour, so do this on a day you can finish, and tear it down the same day.

Tested on 2026-12-17: all 15 pods Running on EKS, the shop reachable through the ALB, and a test order placed.

### How the EKS overlay works

`overlays/eks` doesn't copy anything. It builds on `overlays/kind` and adds one file:

```yaml
# deploy/kustomize/overlays/eks/kustomization.yaml
resources:
  - ../kind         # namespace, GHCR pull secret, pinned image digests, base services
  - ingress.yaml    # the only EKS-specific part
```

So both clusters always run the same digests: a promotion PR that bumps `overlays/kind` updates EKS too, with nothing to copy. `ingress.yaml` asks the AWS Load Balancer Controller for an internet-facing ALB (HTTP on port 80) that sends traffic straight to the `frontend-proxy` pods (`target-type: ip`). To keep the shop private, uncomment `alb.ingress.kubernetes.io/inbound-cidrs` and set your IP.

To see what Argo CD will apply, build the overlay yourself:

```powershell
kubectl kustomize deploy/kustomize/overlays/eks
```

### 1. Point kubectl at EKS

```powershell
cd terraform\eks
terraform output -raw configure_kubectl | Invoke-Expression
kubectl config current-context    # should end in :cluster/devsecops-eks
kubectl get nodes                 # 2 nodes Ready
kubectl -n kube-system get deploy aws-load-balancer-controller   # 1/1 ready
```

Every `kubectl` command below now goes to EKS. To go back to kind later: `kubectl config use-context kind-ecommerce`.

### 2. Install Argo CD

The same install as on kind:

```powershell
kubectl create namespace argocd
kubectl apply -n argocd --server-side -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.7/manifests/install.yaml
kubectl -n argocd rollout status deploy/argocd-server
```

Argo CD stays private: its UI is only reachable through `kubectl port-forward`, never through the ALB.

### 3. Images come from ECR

On EKS the 4 pilot images are pulled from Amazon ECR, not GHCR. `overlays/eks` only swaps the registry; tag and digest still come from `overlays/kind`. `.github/workflows/ecr.yml` copies each promoted digest from GHCR to ECR (with its Cosign signature and SBOM attestation) whenever a promotion PR is merged, signing in to AWS through GitHub OIDC. The nodes read ECR through their node role, so EKS needs no pull secret. The storefront images are public on GHCR.

Before the first session (and whenever the overlay pins digests that aren't in ECR yet), run the copy by hand: GitHub > Actions > **ecr** > Run workflow. It needs the repo variable `AWS_ECR_ROLE_ARN` (see `terraform/README.md`). Check the run summary: every pilot should say "copied" or "already there", with the signature verified.

`overlays/eks/kustomization.yaml` contains your AWS account ID in the ECR registry name. An account ID is not a secret on its own, but it is public in this repo.

The repo itself is public, so Argo CD doesn't need the repo token here. If you make the repo private again, create the `repo-devsecops-project` secret from kind step 5 too.

### 4. Create the Argo CD app

```powershell
cd <repo folder>
git pull
kubectl apply -f deploy/argocd/project.yaml -f deploy/argocd/application-eks.yaml
kubectl -n ecommerce get pods -w     # Ctrl+C when all 15 are 1/1 Running
```

### 5. Open the shop

The ALB takes 2 to 3 minutes to appear, and its DNS name a minute or two more to resolve:

```powershell
kubectl -n ecommerce get ingress shop    # ADDRESS column = k8s-ecommerc-shop-....us-east-2.elb.amazonaws.com
```

Browse to `http://<ADDRESS>`, and type the `http://` yourself. The ALB only listens on HTTP, and Chrome tries `https://` first for an address with no scheme, which times out. If the Ingress has no ADDRESS after 5 minutes: `kubectl -n kube-system logs deploy/aws-load-balancer-controller`.

The shop is open to the internet while it runs. To limit it to your IP, uncomment `inbound-cidrs` in `overlays/eks/ingress.yaml` before the session.

The Argo CD UI works the same as on kind: kind step 9 (password, then port-forward).

### 6. Try GitOps: change through Git, and self-heal

Two experiments that show Git is the source of truth. The `ecommerce-eks` app watches `main` with automated sync and self-heal on.

**Change through Git.** Edit `deploy/kustomize/base/frontend/deployment.yaml`, change `replicas: 1` to `replicas: 2`, then commit and push to `main` (or merge a PR, so CI runs first). In the Argo CD UI, click **Refresh** on `ecommerce-eks` (it polls about every 3 minutes; Refresh skips the wait). The app shows OutOfSync, syncs, and a second frontend pod appears:

```powershell
kubectl -n ecommerce get pods -l app.kubernetes.io/name=frontend
```

**Self-heal (drift correction).** Change the cluster directly, bypassing Git:

```powershell
kubectl -n ecommerce scale deploy/frontend --replicas=4
kubectl -n ecommerce get pods -l app.kubernetes.io/name=frontend -w
```

Within seconds Argo CD sees that the cluster no longer matches Git and scales back to 2. That `-w` output, or the app's History in the UI, is the screenshot that shows it.

**Afterwards**, set `replicas` back to 1 in Git. The base is shared, so a replica change in `base/` also reaches your kind cluster. To change only EKS, patch it in `overlays/eks/kustomization.yaml` instead.

### 7. Tear down and verify (same day)

The cluster costs about $5 a day if you leave it, so finish with this. The order matters: the ALB is created by the AWS Load Balancer Controller from the `shop` Ingress, so the Ingress has to go while the controller still runs. If `terraform destroy` runs first, the ALB and its security groups are left behind and block the VPC from being deleted.

**1. Remove the app (and with it the Ingress).**

```powershell
kubectl -n argocd delete application ecommerce-eks   # waits until Argo CD has deleted the app's resources
kubectl -n ecommerce get ingress                     # "No resources found"
```

`application-eks.yaml` has the `resources-finalizer.argocd.argoproj.io` finalizer, so deleting the app also deletes everything it deployed, including the `shop` Ingress, and the controller then removes the ALB. If you created the app before this finalizer was added, apply `application-eks.yaml` again first, or the Ingress stays: then delete it yourself with `kubectl -n ecommerce delete ingress shop`. Don't uninstall the controller or Argo CD yourself; `terraform destroy` does that after the ALB is gone.

**2. Wait for the ALB to disappear** (1 to 2 minutes):

```powershell
aws elbv2 describe-load-balancers --region us-east-2 --query "LoadBalancers[].LoadBalancerName"   # repeat until []
```

**3. Destroy the stack.**

```powershell
cd terraform\eks
terraform destroy
```

- It should list about 60 or more resources to destroy. If it says **0 to destroy**, stop: this folder isn't connected to the S3 state (run `terraform init -backend-config=backend.hcl` first), and the cluster is still running.
- If it prompts for `admin_cidrs`, `terraform.tfvars` is missing from this folder. Any valid value works for a destroy: type `["203.0.113.7/32"]` (with brackets and quotes), or press Ctrl+C, run `Copy-Item terraform.tfvars.example terraform.tfvars`, and destroy again.
- It takes about 10 to 15 minutes and ends with `Destroy complete!`.

**4. Verify in the AWS console.** Set the Region to **US East (Ohio) us-east-2** for everything except Billing.

Should be gone (these cost money):

| Where | What you should see |
|---|---|
| EKS > Clusters | No cluster |
| EC2 > Instances | The 2 worker nodes `Terminated`, nothing `Running` |
| EC2 > Load Balancers, EC2 > Target Groups | Both empty |
| EC2 > Volumes | No `Available` (unattached) volumes |
| EC2 > Elastic IPs | None (there's no NAT gateway, so there never were any) |
| VPC > Your VPCs | Only the default VPC; no `k8s-...` security groups or leftover network interfaces |
| KMS > Customer managed keys | The EKS key shows `Pending deletion`. That's normal: AWS deletes it after the 7-day waiting period |
| CloudWatch > Log groups | No `/aws/eks/devsecops-eks/cluster` |

Should still be there (from `terraform/bootstrap`, cents a month):

- **S3:** the `devsecops-tfstate-...` bucket
- **ECR:** the 4 `devsecops/<service>` repositories
- **IAM:** the GitHub OIDC identity provider and the `devsecops-github-ecr-push` role

The same check from the CLI:

```powershell
aws eks list-clusters --region us-east-2                                      # "clusters": []
aws ec2 describe-instances --region us-east-2 --filters Name=instance-state-name,Values=running --query "Reservations[].Instances[].InstanceId"   # []
aws ec2 describe-vpcs --region us-east-2 --filters Name=tag:Project,Values=devsecops --query "Vpcs[].VpcId"   # []
aws ec2 describe-volumes --region us-east-2 --filters Name=status,Values=available --query "Volumes[].VolumeId"   # []
```

**5. The next day:** Billing > Cost Explorer should show EKS and EC2 charges stopping on the teardown day. Resource Groups > Tag Editor (all resource types, tag `Project` = `devsecops`) should list only the bootstrap items.

## Daily use

- Stop for the day: `kind delete cluster --name ecommerce` (deletes everything; redo steps 2, 3, 5 and 6 next time).
- Or just quit Docker Desktop; the cluster comes back when Docker starts.
- Try self-heal: `kubectl -n ecommerce scale deploy/ad --replicas=0`, then watch Argo CD put it back to 1.

## Security settings in the manifests

The 4 pilots, flagd and valkey run as a non-root user with a read-only root filesystem, no Linux capabilities, no privilege escalation, the default seccomp profile, and no Kubernetes API token. The 9 upstream storefront images get no privilege escalation, the default seccomp profile and no API token, but not non-root or a read-only filesystem, because some of them run as root or write their config at start (Envoy, nginx). Each container has memory limits and gRPC, HTTP or TCP health probes. The Argo CD project only allows this repo and the `ecommerce` namespace.
