# luanti-eks

Production-minded, multi-world **Luanti** (formerly Minetest) game server platform on **Google Kubernetes Engine (GKE)** — built with 3-layer modular Terraform, dual keyless authentication (GKE Workload Identity + GitHub OIDC), zero-downtime SQLite hot backups, enforced DevSecOps CI gates, GMP observability, and real-bill FinOps analysis.

> **Why is the repository named `luanti-eks`?** The project started locally on `kind` targeting AWS EKS, then pivoted to GCP GKE (`asia-southeast1`) to utilize cloud credits and explore GKE Standard, Managed Service for Prometheus, and regional LoadBalancer billing nuances.

**Core Pattern:** One world = one `StatefulSet` + one `PersistentVolumeClaim` + one L4 UDP `LoadBalancer` Service (+ one dedicated backup `ServiceAccount` & `CronJob`).

---

## Highlights

- **3-Layer Terraform + Reusable Module (`for_each`)**: Isolated remote states (`bootstrap` / `infra` / `apps`) to limit blast radius and tear down compute safely while preserving state, backups, and CI identity.
- **Dual Keyless Authentication (Zero Long-Lived Secrets)**: GKE Workload Identity for in-cluster GCS backups; GitHub Actions OIDC + Workload Identity Federation (WIF) for read-only CI `terraform plan`.
- **Zero-Downtime SQLite Hot Backups & DR**: Dual-container `CronJob` using SQLite `VACUUM INTO` so players are never kicked offline; game pods never receive cloud storage credentials.
- **Enforced DevSecOps CI Gates**: Checkov (`83 passed / 0 failed / 8 skipped`) and Trivy (`0 HIGH/CRITICAL` across 8 targets) running as hard gates on every PR with documented Risk Acceptance.
- **Right-Sized Observability (GMP + Cloud Logging)**: Managed Prometheus (`6m / 52M` Requests) plus log-based metrics and a 6-panel Cloud Monitoring dashboard — zero sidecars added to game servers.
- **Real-Bill FinOps**: Measured `kubectl top` utilization and actual SKU billing breakdown (`12/21–12/23`, gross MYR 2.18) revealing that the control plane (`70.2%`) and node memory (`63%`) drive architecture decisions.

---

## Architecture

![End-to-End Architecture Diagram](docs/assets/architecture.png)
<!-- TODO (draw.io): Replace docs/assets/architecture.png with the full architecture diagram. -->

### Key Design Decisions

| Decision | Rationale |
| --- | --- |
| **L4 UDP LoadBalancer (No Ingress)** | Kubernetes Ingress only handles HTTP/HTTPS (host/path routing). Luanti speaks pure UDP on `containerPort: 30000`, so each world exposes its own external UDP port (`30000`, `30001`, ...). |
| **Separate L4 LB per World (≤ 5 worlds)** | A single `Service` cannot map different ports to different pod selectors. On GCP, regional forwarding rules bill under **`Forwarding Rule Minimum`** (first 5 rules bundled), so keeping 1 LB per world avoids extra L4 proxy Pod overhead and preserves clean isolation without extra rule fees. Consolidation behind an L4 UDP proxy (e.g., Nginx `stream` / Envoy) only pays off at **> 5 worlds**. |
| **3-Layer Terraform State Isolation** | `bootstrap/` holds persistent state, backup buckets (`force_destroy = false`), and GitHub OIDC resources. `infra/` and `apps/` maintain separate GCS prefixes (`infra/state`, `apps/state`) so compute can be destroyed on demand without touching persistent data. |
| **`for_each` over `count` + Single Namespace** | Worlds are keyed by name (`"world1"`, `"world2"`) so adding or removing one world never recreates others. `kubernetes_namespace.luanti` is created once in `apps/` (`create_namespace = false` in the module) to avoid `for_each` race conditions. |
| **Module vs. Helm Chart Boundary** | `charts/luanti-world/` owns Kubernetes manifests and safe defaults. `terraform/modules/luanti-world/` validates inputs and passes overrides via `yamlencode()` (`reset_values = false` preserves Chart defaults). |
| **GKE Standard Zonal + Spot (`e2-medium`)** | Single zonal Spot node in `asia-southeast1-b` (moved from `-a` after `GCE_STOCKOUT`) with `deletion_protection = false` on the cluster for fast lab teardown. Runs GKE `v1.36.6-gke.1146000` (`REGULAR` channel) without a temporary `default-pool`. |
| **Managed Prometheus over Self-Hosted** | Self-hosted Prometheus + Grafana cannot fit comfortably beside two worlds on a single `e2-medium` node (CPU Requests already reached `836m / 940m` in Phase 3). GMP keeps collector footprint minimal. |

---

## Repository Structure

```text
luanti-eks/
├── .github/workflows/
│   └── ci.yml                       # 3-job PR pipeline: Validate/Lint, Checkov/Trivy, OIDC Plan
├── .trivyignore                     # Documented false positive & risk-acceptance rules
├── charts/luanti-world/             # Custom Helm chart (1 release = 1 world)
│   ├── Chart.yaml
│   ├── values.yaml                  # Safe defaults (Luanti 5.18.1, security context, probes/limits)
│   └── templates/
│       ├── configmap.yaml           # minetest.conf (checksum/config triggers rolling restart)
│       ├── service.yaml             # UDP Service (NodePort locally / LoadBalancer on GKE)
│       ├── statefulset.yaml         # install-game initContainer + hardened luanti server
│       ├── backup-serviceaccount.yaml  # Dedicated KSA annotated for Workload Identity
│       └── backup-cronjob.yaml      # Dual-container hot backup CronJob
├── local/                           # Local kind test setup
│   ├── kind-config.yaml             # Maps host UDP 30000/30001 into kind
│   ├── world1.values.yaml
│   └── world2.values.yaml
├── scripts/                         # Operational helper scripts
│   ├── backup-world.sh              # Trigger manual backup Job & immediately delete to release PVC lock
│   └── restore-world.sh             # Scale world to 0, restore from GCS snapshot, scale back up
├── terraform/
│   ├── bootstrap/                   # Persistent layer (state bucket, 90d backup bucket, GitHub OIDC)
│   │   ├── versions.tf
│   │   ├── variables.tf
│   │   ├── main.tf
│   │   ├── github-oidc.tf
│   │   ├── outputs.tf
│   │   └── terraform.tfvars.example
│   ├── infra/                       # Ephemeral layer (VPC, GKE Spot, IAM, GMP, Monitoring)
│   │   ├── versions.tf
│   │   ├── backend.tf
│   │   ├── variables.tf
│   │   ├── main.tf
│   │   ├── monitoring.tf            # 2 log-based metrics + 6-panel Cloud Monitoring dashboard
│   │   ├── outputs.tf
│   │   └── terraform.tfvars.example
│   ├── modules/luanti-world/        # Reusable Terraform module wrapping the Helm chart
│   │   ├── variables.tf
│   │   ├── main.tf
│   │   └── outputs.tf
│   └── apps/                        # Workload layer (namespace + for_each worlds)
│       ├── versions.tf
│       ├── backend.tf
│       ├── variables.tf
│       ├── main.tf
│       ├── outputs.tf
│       └── terraform.tfvars.example
├── docs/
│   ├── assets/                      # Architecture diagrams & screenshots (placeholders)
│   └── dev-logs/                    # Dated engineering & troubleshooting logs
└── README.md
```

---

## Zero-Downtime Hot Backups & Disaster Recovery

![Hot Backup and Disaster Recovery Flow](docs/assets/backup&restore.png)

Backups run as independent `CronJob` workloads without restarting or disconnecting players:

1. **Staggered Schedules (UTC)**: `world1` at `0 20 * * *`, `world2` at `15 20 * * *` — prevents concurrent CPU/memory spikes on a single `e2-medium` node.
2. **Dual-Container Isolation**:
   - `snapshot` (`initContainer`): Mounts the world PVC, executes SQLite `VACUUM INTO` for a consistent hot snapshot, and archives files into an ephemeral `emptyDir` (`/backup`).
   - `upload` (main container): Does **not** mount the game PVC. Reads `/backup` only and uploads to GCS via **GKE Workload Identity** (`luanti-backup-sa`).
3. **Least-Privilege Append-Only Storage**: The backup GSA only holds `roles/storage.objectCreator` on the backup bucket (cannot list, overwrite, or delete historical snapshots). The bucket disables versioning in favor of immutable timestamped filenames, a **90-day lifecycle deletion rule**, and default 7-day soft delete (`604800s`).
4. **Job Lifecycle & PVC Safety**: `restartPolicy: Never` retains failed Pods for log inspection; `ttlSecondsAfterFinished: 600` automatically cleans finished Jobs so the `ReadWriteOnce` PVC lock is released. `scripts/backup-world.sh` deletes manual Jobs immediately after upload confirmation.
5. **Security Boundary**: The `luanti` game container itself holds zero cloud storage permissions.

---

## DevSecOps & CI/CD Pipeline

![GitHub Actions CI Green Gate](docs/assets/pr-check.png)

`.github/workflows/ci.yml` enforces three jobs on pull requests:

1. **`Terraform Validate & Helm Lint`**: `terraform fmt`, `terraform validate` across layers, `helm lint`, and `helm template` checks.
2. **`IaC Security Scan (Checkov & Trivy)`**: Enforced hard gates (`soft_fail: false`, `exit-code: "1"`).
   - **Checkov**: Remediated from `70 passed / 21 failed` to **`83 passed / 0 failed / 8 skipped`**.
   - **Trivy**: Remediated from `6 HIGH` to **`0 HIGH/CRITICAL`** across 8 targets.
3. **`Terraform Plan (infra)`**: Runs read-only (`-lock=false`) via **GitHub OIDC / WIF** (`sts.googleapis.com` → `github-actions-pool` / `github-provider`, bound case-sensitively to `assertion.repository == "Shieliang/sl-minetest-v2"` with zero static JSON keys). Omitted `refs/heads/main` restriction intentionally so PR branches can run read-only plans. Skips `apps/` because the cluster is torn down when idle and `apps/` queries the live cluster via `data.google_container_cluster`.

### Runtime Hardening (Verified Live on GKE)

The `luanti:5.18.1` workload and `install-game` (`alpine:3.20`) initContainer were hardened and verified live on GKE with:
- `readOnlyRootFilesystem: true`
- Non-root **UID `30000`**
- `capabilities.drop: ["ALL"]`
- `terminationGracePeriodSeconds: 60` for clean world flushes on `SIGTERM`

### Risk Acceptance Summary

All skips are resource-scoped with inline justifications (no blanket disables):

- **Trivy `.trivyignore`**:
  - `KSV-0109`: False positive triggered by the boolean `disallow_empty_password = true` setting.
  - `GCP-0061`: Dynamic home ISP IP makes static master authorized networks impractical; production would sit behind VPN/bastion.
- **Checkov `#checkov:skip` / `checkov.io/skip`**:
  - Bucket access logging (`CKV_GCP_62`) omitted to avoid extra lab storage cost.
  - Backup bucket versioning (`CKV_GCP_78`) replaced by immutable timestamps + 90-day lifecycle deletion.
  - WIF branch/ref lock (`CKV_GCP_125`) omitted so PR branches can execute read-only plans.
  - Read-only CI SA (`CKV_GCP_117`, `roles/viewer`) tracked for future splitting into granular viewer roles.

---

## Observability (GMP & Cloud Logging)

![Cloud Monitoring Dashboard](docs/assets/monitor-dashboard1.png)
![Cloud Monitoring Dashboard](docs/assets/monitor-dashboard2.png)

Monitoring resources live in `terraform/infra/monitoring.tf` and follow the cluster lifecycle:

- **GKE Managed Service for Prometheus (GMP)**: Explicitly enabled on the cluster (`collector` + `gmp-operator` request only **`6m` CPU / `52M` memory** combined; measured `8m / 42Mi` via `kubectl top`).
- **6-Panel Cloud Monitoring Dashboard (`Luanti on GKE (luanti-gke)`)**:
  - Container CPU usage (`cores`)
  - Container non-evictable memory (`bytes`)
  - Node CPU allocatable utilization
  - Container restarts (per 5m — catches crashes, OOMKills, and Spot preemptions)
  - `luanti_backup_success` log-based metric (matches `"Backup upload complete."`)
  - `luanti_server_errors` log-based metric (matches `"ERROR["`)

> **Transparency Note:** Luanti does not expose a native Prometheus `/metrics` endpoint. The dashboard relies on GKE system metrics (`kubernetes.io/...`) and Cloud Logging log-based metrics rather than custom game-server metrics.

### Viewing Logs (Live & Post-Teardown)

```bash
# Live container logs while cluster is running
kubectl logs world1-0 -n luanti -c luanti -f
kubectl logs world1-0 -n luanti -c install-game

# Historical logs (available even after terraform destroy)
gcloud logging read \
  'resource.type="k8s_container" AND resource.labels.cluster_name="luanti-gke" AND resource.labels.namespace_name="luanti" AND resource.labels.container_name="luanti"' \
  --project=<PROJECT_ID> --limit=30 --freshness=1d \
  --format="value(timestamp,resource.labels.pod_name,textPayload)"
```

---

## FinOps & Measured Cost Analysis

### Resource Packing Reality (`e2-medium` Spot, 2 Worlds)

- **Baseline (Phase 5, 18 system Pods)**: Requests `615m (65%)` CPU / `41%` memory. With `world1` + `world2` (`50m / 256Mi` each): Requests `715m (76%)` CPU / `59%` memory. (Down from `736m` system baseline in Phase 1 and `836m` total in Phase 3.)
- **Actual Usage (`kubectl top`)**: **`113m (12%)` CPU / `1776Mi (63%)` memory** (`world1-0`: `4m / 22Mi`, `world2-0`: `4m / 19Mi`, `fluentbit-gke`: `15m / 91Mi`).
- **Takeaway**: Actual bin-packing bottleneck on `e2-medium` is **memory**, not CPU.

### Actual Billing SKU Breakdown (Dec 21–23, 2026 — Gross MYR 2.18)

> *Note: Figures below reflect **gross usage charges before free-tier/credit offsets** (`Savings: None` filter in Billing Reports, 1 of 6 projects filtered).*

| SKU | Service | Usage | Gross (MYR) | Share |
| --- | --- | --- | --- | --- |
| `Zonal Kubernetes Clusters` | GKE | `3.72 hr` | RM 1.53 | **70.2%** |
| `Spot Preemptible E2 Instance Core (SG)` | Compute | `2.52 hr` | RM 0.17 | 7.8% |
| `Networking Private Service Connect Partner Select End Point` | Networking | `3.41 hr` | RM 0.14 | 6.4% |
| `Prometheus Samples Ingested` | Monitoring | `413,093` | RM 0.10 | 4.6% |
| `Cloud Load Balancer Forwarding Rule Minimum (asia-southeast1)` | Networking | `0.87 hr` | RM 0.10 | 4.6% |
| `Spot Preemptible E2 Instance Ram (SG)` | Compute | `10.07 GiB-hr` | RM 0.09 | 4.1% |
| `External IP Charge on a Spot Preemptible VM` | Compute | `2.52 hr` | RM 0.03 | 1.4% |
| `Storage PD Capacity in Singapore` | Compute | `0.1 GiB` | RM 0.02 | 0.9% |

Key FinOps takeaways:
1. **Control plane dominates cost (`70.2%`)**, not the Spot VM (`~RM 0.29` including external IP).
2. **Hidden hourly costs**: Private Service Connect (`6.4%`) and default Prometheus sample ingestion (`4.6%` — billed even *before* explicitly enabling GMP in Terraform) easily slip past basic calculators.
3. **Ephemeral teardown is the biggest lever**: At ~RM 0.68/hr gross (~RM 500/month if left running 24/7), destroying `apps/` and `infra/` when idle is far more impactful than micro-optimizing the VM tier.
4. **Disks verified live**: `30GB pd-standard` boot disk + `2 × 5Gi pd-balanced` world PVCs (`standard-rwo`).

---

## Notable Troubleshooting & Lessons Learned

| Issue | Root Cause | Fix |
| --- | --- | --- |
| `asia-southeast1-a` stuck creating cluster (`GCE_STOCKOUT`) | Temporary capacity exhaustion in `-a` blocked node pool provisioning | Removed partial cluster & state entry; moved to `asia-southeast1-b` while keeping Spot |
| `remove_default_node_pool` deprecation | GKE `1.36.6-gke.1146000` (`REGULAR`) natively creates empty clusters | Removed `remove_default_node_pool = true` and `initial_node_count = 1` |
| `world1-0` & PVC stuck `Pending` (`Insufficient cpu`) | System Pods reserved `736m (78%)` CPU on `e2-medium`, leaving less than default `250m` request | Lowered CPU request (`250m` → `100m` → `50m`) with no CPU limit; PVC bound immediately under `WaitForFirstConsumer` |
| `403 CONSUMER_INVALID` during `apps/` plan | Example placeholder `your-gcp-project-id` left in `terraform/apps/terraform.tfvars` | Updated to real project ID and re-planned |
| Backup Job `403` / PVC lock (`pvc-protection`) | Missing read permission during verification / completed backup Job holding `ReadWriteOnce` PVC | Adjusted IAM / separated append-only backup verification; added immediate Job cleanup in `scripts/backup-world.sh` |
| `CKV2_K8S_6` annotation not suppressing alert | Checkov expected Pod-level skip on StatefulSet top-level metadata | Placed `checkov.io/skip` on StatefulSet `metadata.annotations` |

---

## Prerequisites & Setup

- **Local lab**: Docker Desktop (WSL2 backend), `kind`, `kubectl`, `helm`.
- **Cloud deployment**: WSL2 / Linux shell with `terraform >= 1.6.0`, `gcloud` CLI, `kubectl`, `helm`.
- **Client**: Luanti `5.18.1` (client and server minor versions must match).

### 1. Local Deployment (`kind`)

```bash
kind create cluster --config local/kind-config.yaml
helm lint charts/luanti-world -f local/world1.values.yaml

helm upgrade --install world1 charts/luanti-world -f local/world1.values.yaml
helm upgrade --install world2 charts/luanti-world -f local/world2.values.yaml

kubectl get pods,svc,pvc
# Connect with Luanti 5.18.1 client to localhost:30000 (world1) or localhost:30001 (world2)
```

Cleanup local lab:
```bash
helm uninstall world1 world2
kubectl delete pvc -l app.kubernetes.io/name=luanti-world
kind delete cluster --name luanti
```

### 2. Cloud Deployment (GKE via 3-Layer Terraform)

Copy each `terraform.tfvars.example` to `terraform.tfvars` (git-ignored) and fill in `<PROJECT_ID>`, bucket names, and GitHub repository details.

```bash
# Layer 1: Persistent bootstrap (run once; do NOT destroy during normal teardown)
terraform -chdir=terraform/bootstrap init
terraform -chdir=terraform/bootstrap apply

# Layer 2: VPC, GKE Spot cluster, IAM, GMP & Monitoring dashboard
terraform -chdir=terraform/infra init
terraform -chdir=terraform/infra apply

# Configure kubectl
gcloud container clusters get-credentials luanti-gke \
  --zone asia-southeast1-b --project <PROJECT_ID>

# Layer 3: Namespace + multi-world Helm releases via for_each
terraform -chdir=terraform/apps init
terraform -chdir=terraform/apps apply

# Get external UDP LoadBalancer IPs
kubectl get pods,pvc,svc -n luanti
# Refresh kubectl credential
gcloud container clusters get-credentials luanti-gke \
  --zone asia-southeast1-b \
  --project <PROJECT_ID>

kubectl get nodes
```

### 3. Manual Backup & Disaster Recovery

```bash
# Hot backup without kicking players (deletes Job immediately upon completion)
./scripts/backup-world.sh world1 luanti <YOUR_BACKUP_BUCKET>

# Restore latest backup (or pass an explicit gs://... archive URI)
# Scales StatefulSet to 0, restores PVC, and scales back up
./scripts/restore-world.sh world1
./scripts/restore-world.sh world1 gs://<YOUR_BACKUP_BUCKET>/worlds/world1/<ARCHIVE>.tar.gz
```

### 4. Adding a New World (`world3`)

1. Add `luanti/world3-backup` to `backup_k8s_sas` in `terraform/infra/terraform.tfvars` and apply `infra/`.
2. Add a `world3` entry (unique UDP `port`, staggered `backup_schedule`) under `worlds` in `terraform/apps/terraform.tfvars` and apply `apps/`.

### 5. Safe Teardown (Zero Ongoing Compute Cost)

> **Critical:** Because `kubernetes_namespace.luanti` is managed by `terraform/apps/`, destroying `apps/` **deletes the namespace AND all world PVCs**. Always back up every world first!

```bash
# 1. Back up active worlds to GCS
./scripts/backup-world.sh world1 luanti <YOUR_BACKUP_BUCKET>
./scripts/backup-world.sh world2 luanti <YOUR_BACKUP_BUCKET>

# 2. Destroy from top to bottom (leave bootstrap/ intact)
terraform -chdir=terraform/apps destroy
kubectl get ns luanti   # Confirm NotFound before destroying infra

terraform -chdir=terraform/infra destroy

# 3. Verify all 5 billable resource categories return empty ("Listed 0 items.")
for r in "clusters:gcloud container clusters list" \
         "instances:gcloud compute instances list" \
         "disks:gcloud compute disks list" \
         "forwarding-rules:gcloud compute forwarding-rules list" \
         "addresses:gcloud compute addresses list"; do
  echo "=== ${r%%:*} ==="
  ${r#*:} --project <PROJECT_ID>
done
```

---

## Known Limitations & Future Improvements

- **No Alerting Policies yet**: Dashboard requires manual inspection; next step is adding Cloud Monitoring alerts for `< 1` backup success in 25 hours and `luanti_server_errors > 0`.
- **No Native Game Metrics**: Luanti lacks a Prometheus `/metrics` endpoint (consider a log-based player login metric using `ACTION[Server]: ... joins game.` verified in `5.18.1`).
- **CI Supply-Chain & Coverage Enhancements**: Pin `aquasecurity/trivy-action` from `@master` to a verified release tag, add Helm template scanning with `--set backup.enabled=true`, and add `trivy image` CVE scanning.
- **IAM Least-Privilege Refinement**: Split `github-actions-ci` `roles/viewer` into granular predefined viewer roles (`CKV_GCP_117`).
- **Pending Verification & Docs**: Run dedicated `restore-world.sh world2` DR drill, verify GCP net billing after credit/savings offsets, and optionally publish self-hosted Prometheus/Grafana views on a scaled node.

---

## Development Logs

- **FinOps & Cost Analysis**: Full SKU breakdown, rightsizing data, and LoadBalancer cost trade-offs in [`docs/finops.md`](docs/finops.md).
- Detailed daily implementation notes, raw command outputs, and troubleshooting history live under [`docs/dev-logs/`](docs/dev-logs/).