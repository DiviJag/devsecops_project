# Deploy the pilot services to kind with Argo CD

This folder holds the Kubernetes setup for Phase 3 of the DevSecOps plan.

```
deploy/
  kustomize/
    base/                 # flagd, valkey-cart and the 4 pilot services (no image tags)
    overlays/kind/        # namespace "ecommerce", GHCR pull secret, image digests
  argocd/
    project.yaml          # Argo CD project: only this repo, only the ecommerce namespace
    application.yaml      # Argo CD app: syncs overlays/kind from main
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

The other 16 services are not deployed yet, so there is no web UI. The 4 pilots are gRPC services; you check them with `kubectl`.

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
kubectl apply -n argocd --server-side -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.6/manifests/install.yaml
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

Press Ctrl+C once all 6 pods (ad, cart, payment, product-catalog, flagd, valkey-cart) are `Running` and `1/1` ready. The services start up to a minute apart; cart may restart once while valkey starts.

Useful checks:

```powershell
kubectl -n ecommerce logs deploy/product-catalog   # should say "Loaded N products"
kubectl -n ecommerce describe pod -l app.kubernetes.io/name=cart   # events, if a pod is stuck
```

`ImagePullBackOff` means the `ghcr-pull` secret is missing or the package token is wrong. Fix the secret, then `kubectl -n ecommerce delete pod --all` to retry.

The services log errors about `otel-collector`: there is no collector in this cluster yet. That's expected and harmless.

### 8. Open the Argo CD UI

```powershell
# admin password
$p = kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}"
[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p))

# keep this running, then browse to https://localhost:8080 (accept the certificate warning)
kubectl -n argocd port-forward svc/argocd-server 8080:443
```

Log in as `admin`. The `ecommerce-kind` app should be Synced and Healthy.

### 9. Let CI open tag-bump PRs

In the repo on GitHub: Settings > Actions > General > Workflow permissions > tick "Allow GitHub Actions to create and approve pull requests" > Save.

After that, every push to `main` that builds new images opens a PR titled `deploy(kind): promote ...` with a table of the new digests. PRs opened by GitHub Actions don't run other workflows, so the PR shows no checks; it only changes tags.

## Daily use

- Stop for the day: `kind delete cluster --name ecommerce` (deletes everything; redo steps 2, 3, 5 and 6 next time).
- Or just quit Docker Desktop; the cluster comes back when Docker starts.
- Try self-heal: `kubectl -n ecommerce scale deploy/ad --replicas=0`, then watch Argo CD put it back to 1.

## Security settings in the manifests

Every pod runs as a non-root user with a read-only root filesystem, no Linux capabilities, no privilege escalation, the default seccomp profile, and no Kubernetes API token. Each container has memory limits and gRPC (or TCP) health probes. The Argo CD project only allows this repo and the `ecommerce` namespace.
