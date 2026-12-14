# hcl_test_sk — Sample app on EKS + AKS (multi-cloud), end to end

Spring Boot app → Maven/Docker build → **Artifactory** → deployed with **Helm** to **AWS EKS** and/or **Azure AKS**.
Infrastructure by **Terraform** (VPC/VNet, clusters, backup storage, monitoring), pipelines by **GitHub Actions** with **OIDC** (no cloud keys stored).

```mermaid
flowchart LR
  dev[git push] --> ci[ci.yml<br/>build + test + lint]
  ci -->|main| art[(Artifactory<br/>maven-local + docker-local)]
  infra[infra.yml<br/>Terraform] --> aws[AWS: VPC + EKS]
  infra --> az[Azure: VNet + AKS]
  plat[platform.yml] --> aws & az
  art --> dep[deploy.yml<br/>Helm]
  dep --> aws & az
  subgraph each cluster
    t[Traefik ingress] --> app[sample-app]
    prom[Prometheus + Grafana + Alertmanager] -.scrape.-> app
    vel[Velero] -.backup.-> store[(S3 / Blob)]
  end
```

## What is in the repo

| Path | What it does |
|---|---|
| `app/` | Spring Boot 3 (Java 21) app: `/`, `/actuator/health/{liveness,readiness}`, `/actuator/prometheus`. Multi-stage non-root Dockerfile |
| `helm/sample-app/` | One chart for both clouds: Deployment, Service, Ingress, HPA, PDB, ServiceMonitor, PrometheusRule (alerts). `values-eks.yaml` / `values-aks.yaml` |
| `infra/aws/bootstrap/` | One-time: S3 state bucket, GitHub OIDC provider, IAM role for Actions |
| `infra/aws/` | VPC (3 AZ, public/private/intra subnets, NAT, flow logs), EKS (managed nodes, access entries, EBS CSI, CloudWatch Container Insights, control-plane logs), Velero S3 bucket + IRSA role |
| `infra/azure/bootstrap/` | One-time: state storage account, Entra app + federated credentials for Actions |
| `infra/azure/` | Resource group, VNet + subnets + NSG, AKS (CNI overlay, Calico, 3 zones, autoscaler, workload identity), Log Analytics + Container Insights + diagnostic logs + metric alerts, Velero storage (GRS) + workload identity |
| `platform/` | Helm values: Traefik ingress, kube-prometheus-stack, Velero (daily app + weekly cluster backups), gp3 StorageClass |
| `.github/workflows/` | `ci` → `infra` → `platform` → `deploy` |

## Network layout

| Cloud | CIDR | Subnets |
|---|---|---|
| AWS VPC | `10.10.0.0/16` | private `/20` ×3 (nodes), public `/24` ×3 (NLB, NAT), intra `/24` ×3 (EKS control-plane ENIs) |
| Azure VNet | `10.20.0.0/16` | `snet-aks-nodes 10.20.0.0/20`, `snet-private-endpoints 10.20.16.0/24`; pods `192.168.0.0/16` (overlay), services `172.16.0.0/16` |

Non-overlapping, so the two networks can be peered later (VPN / interconnect) if needed.

## Setup — step by step

### 1. Artifactory (one time)
Create repos `maven-local`, `maven-snapshot-local`, `docker-local` and an access token for a service user.

### 2. Bootstrap the clouds (one time, from your laptop)
```bash
# AWS (needs admin creds locally: aws configure / SSO)
cd infra/aws/bootstrap && terraform init && terraform apply
#   -> outputs: tfstate_bucket, github_actions_role_arn

# Azure (az login as subscription Owner)
cd infra/azure/bootstrap && terraform init && terraform apply -var subscription_id=<SUB_ID>
#   -> outputs: AZURE_CLIENT_ID, AZURE_TENANT_ID, AZURE_SUBSCRIPTION_ID, tfstate_storage_account
```

### 3. GitHub secrets
Repo → **Settings → Secrets and variables → Actions → New repository secret**

| Secret | Value from |
|---|---|
| `ARTIFACTORY_HOST` | e.g. `mycompany.jfrog.io` (no `https://`) |
| `ARTIFACTORY_USER` / `ARTIFACTORY_TOKEN` | Artifactory service user + token |
| `AWS_ROLE_ARN` | AWS bootstrap output `github_actions_role_arn` |
| `TF_STATE_BUCKET` | AWS bootstrap output `tfstate_bucket` |
| `AWS_ADMIN_PRINCIPAL_ARNS` | optional, JSON list e.g. `["arn:aws:iam::123:user/siva"]` for your own kubectl access |
| `AZURE_CLIENT_ID` / `AZURE_TENANT_ID` / `AZURE_SUBSCRIPTION_ID` | Azure bootstrap outputs |
| `AZURE_TF_STATE_SA` | Azure bootstrap output `tfstate_storage_account` |
| `GRAFANA_ADMIN_PASSWORD` | any strong password |
| `ALERT_EMAIL` | optional, enables Azure Monitor email alerts |

Then **Settings → Environments → New environment `production`** → add yourself as *Required reviewer* (manual approval gate for apply/deploy).

### 4. Run the pipelines (Actions tab)

| Order | Workflow | Inputs | Result |
|---|---|---|---|
| 1 | `infra` | cloud=`aws`, action=`plan` → then `apply` | VPC + EKS (~15–20 min) |
| 2 | `infra` | cloud=`azure`, action=`plan` → then `apply` | VNet + AKS (~10 min) |
| 3 | `platform` | cloud=`aws` / `azure` | Traefik, Prometheus/Grafana, Velero, pull secret |
| 4 | merge to `main` | — | `ci` publishes JAR + image `docker-local/sample-app:<sha>` |
| 5 | `deploy` | cloud=`aws` / `azure` / `both`, image_tag=`<sha>` | Helm deploy + rollout check + smoke test; URL in run summary |

Auto-deploy after every green `ci` on main: set repo **variable** `AUTO_DEPLOY_CLOUDS` = `["aws","azure"]`.

## Monitoring

| Layer | AWS | Azure |
|---|---|---|
| App metrics + alerts | Prometheus scrapes `/actuator/prometheus`; alerts: 5xx > 5%, p95 > 1s, restarts, app down | same |
| Dashboards | Grafana (`kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80`) | same |
| Cluster / node | CloudWatch Container Insights | Azure Monitor Container Insights + CPU/memory metric alerts |
| Control plane logs | CloudWatch (api, audit, authenticator) | Log Analytics (apiserver, audit-admin, autoscaler) |
| Network | VPC flow logs → CloudWatch | NSG on node subnet |

Configure Alertmanager receivers (Slack/email) in `platform/kube-prometheus-stack.yaml`.

## Backup & restore (Velero)

| Schedule | When (IST) | Scope | Retention |
|---|---|---|---|
| `daily-apps` | 01:30 daily | `sample-app` namespace + volume snapshots | 30 days |
| `weekly-cluster` | 02:30 Sunday | all namespaces except kube-system, velero | 90 days |

```bash
velero backup create manual-$(date +%s) --include-namespaces sample-app --wait
velero backup get
velero restore create --from-backup <backup-name> --wait
```
Storage: S3 (versioned, encrypted, lifecycle) on AWS; Blob GRS (versioned, soft delete) on Azure. Auth via IRSA / Entra workload identity — no keys.

## Cost and cleanup
Rough running cost (dev sizing, on-demand): **EKS ≈ $0.10/h control plane + 2× t3.large + NAT ≈ $6–8/day**; **AKS Free tier + 2× D4s_v5 ≈ $9–11/day** (estimates, MEDIUM confidence — check the AWS/Azure pricing calculators for your region).

Tear down: `infra` workflow → action=`destroy` for each cloud. The Velero S3 bucket has `force_destroy = false`, so empty it first (or keep it, on purpose, to protect backups).

## Notes / to harden for production
- Bootstrap roles are broad (AdministratorAccess / Contributor + UAA) — scope them down.
- Restrict EKS public endpoint (`cluster_endpoint_public_access_cidrs`); enable Entra ID RBAC on AKS; AKS `sku_tier = "Standard"`.
- `single_nat_gateway = false` for NAT HA; add TLS (cert-manager) on the ingress.
- Ingress uses **Traefik** because the community ingress-nginx controller was retired in March 2026.
