# FinOps & Cost Analysis — Luanti on GKE

> **Scope:** Real-bill SKU analysis, resource rightsizing, and cost-driven architecture trade-offs for running multi-world **Luanti** (`5.18.1`) on **Google Kubernetes Engine (GKE)** Standard (`asia-southeast1` / `asia-southeast1-b`).  
> **Primary Goal:** Validate infrastructure assumptions against actual billing data and keep idle cloud spend at **MYR 0.00** via fast, safe teardown.

---

## Executive Highlights

- **Control plane, not compute, dominates the bill:** Across Dec 21–23, 2026 (`MYR 2.18` gross), **`Zonal Kubernetes Clusters` accounted for `70.2%`** (`RM 1.53`), whereas the `e2-medium` Spot VM plus its external IP totaled only **`13.3%`** (`RM 0.29`).
- **Memory — not CPU — is the real bottleneck:** Live `kubectl top` measurements showed the single `e2-medium` Spot node at **`113m (12%)` CPU** versus **`1776Mi (63%)` memory**, even though static Requests sat at `715m (76%)` CPU.
- **Hidden costs matter:** `Networking Private Service Connect Partner Select End Point` (`6.4%`) and default `Prometheus Samples Ingested` (`4.6%`, billed even *before* explicitly enabling GMP in Terraform) slipped past naive VM-only estimates.
- **Independent L4 LoadBalancers are optimal up to 5 worlds:** The SKU `Forwarding Rule Minimum (asia-southeast1)` confirms bundled regional pricing for the first 5 forwarding rules; consolidating behind an L4 UDP proxy Pod only pays off above 5 worlds.
- **Ephemeral teardown beats micro-optimization:** At roughly `~RM 0.68/hr` gross (`~RM 500/month` if left running 730 hours 24/7), destroying `apps/` and `infra/` when idle saves far more than tuning VM tiers or disk types.

---

## 1. Billing Methodology & Scope Caveats

> **Read before comparing totals:** The numbers below reflect **gross usage charges before free-tier, savings, or credit offsets**.

![GCP Billing Reports SKU Breakdown](docs/assets/finops-billing-sku.png)
<!-- TODO (screenshot): Replace with a cropped GCP Billing Reports screenshot (Group by: SKU, project masked/scrubbed, showing daily bars and SKU table). -->

- **Reporting Window:** Dec 21–23, 2026 (daily gross totals: ~`RM 0.85` on Dec 21, ~`RM 0.51` on Dec 22, ~`RM 0.83` on Dec 23). Dec 24–25 runs were not yet fully posted because GCP Billing reports lag several hours to a day+ and bucket dates in **Pacific Time (UTC-8)** (16 hours behind Kuala Lumpur `UTC+8`).
- **Active Filters at Capture Time:** `Group by: SKU`, **`Savings: None`** (`MYR 0.00` savings displayed), and **`1 of 6` projects** selected. Net charges *after* checking free-tier / credit offsets remain **pending verification** (see [Section 7](#7-pending-verification-items)).
- **Excluded Calculator Estimates:** Initial Pricing Calculator snapshots (`$103.61/mo` vs `$91.55/mo`, `$12.06/mo` / `11.6%` variance) were captured under a private custom pricing profile without expanding line-item details. They are intentionally **excluded** from this analysis until re-checked against public list pricing.
- **Rounding Note:** Derived hourly unit rates calculated from two-decimal-place MYR totals (especially `RM 0.10` and `RM 0.02` lines) carry noticeable rounding variance over short lab sessions.

---

## 2. Actual SKU Billing Breakdown (Dec 21–23, 2026)

| SKU Name | Service | SKU ID | Usage | Gross (MYR) | Share | Approx. Rate |
| --- | --- | --- | --- | ---: | ---: | --- |
| `Zonal Kubernetes Clusters` | GKE | `6B92-A835-08AB` | `3.72 hour` | RM 1.53 | **70.2%** | ~RM 0.411/hr |
| `Spot Preemptible E2 Instance Core (SG)` | Compute | `7217-D10E-E65B` | `2.52 hour` | RM 0.17 | 7.8% | ~RM 0.067/hr |
| `Networking Private Service Connect Partner Select End Point` | Networking | `6882-BFB0-B7E5` | `3.41 hour` | RM 0.14 | 6.4% | ~RM 0.041/hr |
| `Prometheus Samples Ingested` | Monitoring | `A4E4-DF03-CDB6` | `413,093 count` | RM 0.10 | 4.6% | ~RM 0.242 / 1M samples |
| `Cloud Load Balancer Forwarding Rule Minimum (asia-southeast1)` | Networking | `BD15-114E-9273` | `0.87 hour` | RM 0.10 | 4.6% | ~RM 0.115/hr |
| `Spot Preemptible E2 Instance Ram (SG)` | Compute | `32B3-29BC-0D1E` | `10.07 GiB-hr` | RM 0.09 | 4.1% | ~RM 0.036/hr (~4 GiB) |
| `External IP Charge on a Spot Preemptible VM` | Compute | `4AF8-7C1F-39C4` | `2.52 hour` | RM 0.03 | 1.4% | ~RM 0.012/hr |
| `Storage PD Capacity in Singapore` | Compute | `0572-568A-4FC4` | `0.1 GiB` | RM 0.02 | 0.9% | Low-volume rounded |
| **Total (Gross)** | | | | **RM 2.18** | **100.0%** | **~RM 0.68/hr combined** |

### Five Takeaways from the Raw Bill

1. **GKE Control Plane Dominates (`70.2%`):** Running an `e2-medium` Spot VM (core + RAM = `RM 0.26`, ~`RM 0.103/hr`, `11.9%`) plus node external IP (`RM 0.03`, `1.4%`) was a minor line item next to the zonal cluster management charge (`RM 1.53`). *(Note: Verify whether the account's free-tier cluster credit offsets this SKU under `Savings` — or was already consumed by another project in the same billing account.)*
2. **Default Prometheus Ingestion Was Already Active:** `413,093` samples (`RM 0.10`) were billed during Dec 21–23 *before* `monitoring_config { managed_prometheus { enabled = true } }` was explicitly declared in `terraform/infra/main.tf`. Reference USD list pricing noted earlier was `$0.060 / million samples` (confirm exact regional SKU pricing in Billing before scaling sample volume).
3. **Unaccounted Hourly Network Overhead:** `Private Service Connect Partner Select End Point` ran for `3.41 hr` (`RM 0.14`, `6.4%`) tracking cluster uptime closely. Exact GKE subsystem ownership is pending verification.
4. **Idle Control-Plane Skew:** Billed durations show **`3.72 hr` cluster vs `2.52 hr` VM vs `0.87 hr` LoadBalancer**. Leaving the cluster provisioned during debugging/troubleshooting without active game worlds burns the largest share of the budget.
5. **GCS Backup Storage Is Negligible:** World archives remain tiny (`world1`: two valid snapshots totaling `3.54 MiB`; `world2`: `~875 KiB` per snapshot). With the **90-day lifecycle deletion rule**, even 100 daily snapshots at `~1.65 MiB` each would consume only `~165 MiB` — below visible cent-level billing lines during short runs.

---

## 3. Rightsizing & Resource Packing (`e2-medium` Spot)

![Requests vs Actual Utilization on e2-medium](docs/assets/finops-utilization.png)
<!-- TODO (chart / draw.io): Side-by-side bar chart comparing Allocatable vs Requests vs Actual (kubectl top) for CPU and Memory on e2-medium Spot (Phase 5). -->

### Cluster Capacity Evolution (Single `e2-medium`, Allocatable `940m` CPU / ~`2.8 GiB` RAM)

| Phase / State | System Pods Baseline (Requests) | Total Requests (with Game Worlds) | Key Event / Adjustment |
| --- | --- | --- | --- |
| **Phase 1 (1 world)** | `736m (78%)` CPU / `~1.36 GiB (49%)` RAM | `world1` default `250m` failed (`Insufficient cpu`) | Lowered `world1` CPU request to `100m` (no CPU limit); Pod scheduled immediately |
| **Phase 3 (2 worlds)** | `736m` CPU | `836m (88%)` CPU / `~1.86 GiB (67%)` RAM | Both worlds set to `50m / 256Mi`; 1 staggered backup Job (`50m / 128Mi`) peaks at `~886m` CPU |
| **Phase 5 (2 worlds + GMP)** | `615m (65%)` CPU / `~1.14 GiB (41%)` RAM | **`715m (76%)` CPU / `~1.64 GiB (59%)` RAM** | 18 system Pods baseline dropped vs Phase 1/3 (cause not yet investigated) |

### Measured Utilization (`kubectl top`, Phase 5 Live Cluster)

| Scope | CPU (Actual) | CPU (Request) | Memory (Actual) | Memory (Request) |
| --- | ---: | ---: | ---: | ---: |
| **Node total (`e2-medium` Spot)** | **`113m (12%)`** | `715m (76%)` | **`1776Mi (63%)`** | `~1676Mi (59%)` |
| `world1-0` (`luanti:5.18.1`) | `4m` | `50m` | `22Mi` | `256Mi` |
| `world2-0` (`luanti:5.18.1`) | `4m` | `50m` | `19Mi` | `256Mi` |
| `gmp-system` (`collector` + `gmp-operator`) | `8m` | `6m` | `42Mi` | `52M` |
| `fluentbit-gke` (highest Pod CPU) | `15m` | — | `91Mi` | — |
| All 20 running Pods (sum) | `~64m` | — | `~605Mi` | — |

### Rightsizing Takeaways

- **Static CPU Requests are heavily over-stated:** Actual node CPU usage (`113m`) is only **`~15.8%`** of requested CPU (`715m`); both game servers combined consume **`8m`** (`8%` of their `100m` request).
- **Memory is the true packing constraint:** With `88%` of CPU idle, the node already sits at **`63%` memory utilization** (including OS/node daemons and caches). Any extra component — such as an L4 proxy or self-hosted Prometheus/Grafana — competes for RAM first.
- **Why Managed Prometheus (GMP) won:** Explicit GMP (`collector` + `gmp-operator`) consumes only **`6m / 52M` Requests** (`8m / 42Mi` live). Self-hosted Prometheus + Grafana could not fit reliably beside two worlds on a single `e2-medium`.
- **Backup CronJob staggering:** Running `world1` (`0 20 * * *` UTC) and `world2` (`15 20 * * *` UTC) 15 minutes apart prevents concurrent backup Pods from spiking CPU/RAM simultaneously on one node.

---

## 4. Networking & Load Balancer Trade-Off (`≤ 5` Worlds vs `> 5` Worlds)

![Load Balancer Consolidation Decision](docs/assets/finops-lb-tradeoff.png)
<!-- TODO (draw.io / chart): Visual comparison of Approach A (Separate L4 LB per world, 2 rules bundled) vs Approach B (1 L4 LB + Nginx stream/Envoy proxy Pod, >5 worlds). -->

Current deployment exposes **two independent External Passthrough UDP LoadBalancers** (`30000/UDP`, `30001/UDP`) = 2 regional Forwarding Rules.

### Why Neither Ingress Nor a Single `LoadBalancer` Service Works

- **No Ingress:** Kubernetes Ingress handles HTTP/HTTPS host/path routing only; Luanti speaks pure UDP.
- **Single `LoadBalancer` Service Fails:** Even if `world2` listened on `containerPort: 30001`, a Kubernetes `Service` supports **only one `selector`**, not per-port backend pod selectors. Sharing one `Service` across both worlds would misroute UDP packets and drop connections.

### Decision Matrix

| Approach | Forwarding Rules | Extra RAM / Ops | Cost Impact (`≤ 5` Worlds) | Verdict |
| --- | --- | --- | --- | --- |
| **Separate L4 LB per world** (current) | 1 per world (`2` today) | Zero proxy overhead; clean isolation | Billed under **`Forwarding Rule Minimum`** (first 5 rules bundled; prior USD reference: `$0.025/hr ≈ $18.25/mo`, `+$0.01/hr` per rule beyond 5) | **Keep (`≤ 5` worlds)** |
| **1 L4 LB + UDP Proxy Pod** (`Nginx stream` / `Envoy`) | `1` total | Consumes scarce node RAM (already `63%`), adds SPOF + UDP forwarding config | Still pays the minimum fee for 1–5 rules — **no fixed-rule savings at 2 worlds** | Defer until **`> 5` worlds** |

*(Note: Assigning one shared static IP across two separate Services helps players memorize a single address, but still creates 2 Forwarding Rules and does not reduce minimum rule fees.)*

---

## 5. Storage Reality Check (`pd-balanced` vs `pd-standard`)

Live inspection confirmed the active disks attached to the cluster:
- **Node boot disk:** `30GB pd-standard` (explicitly pinned in `terraform/infra/main.tf`).
- **World PVCs (`data-world1-0`, `data-world2-0`):** **`2 × 5Gi pd-balanced`**, provisioned automatically by GKE's default `standard-rwo` StorageClass.
- **Cost assessment:** In the Dec 21–23 billing window, `Storage PD Capacity in Singapore` totaled only **`RM 0.02` (`0.9%`)** (`0.1 GiB` billed usage). Switching low-concurrency SQLite saves to `pd-standard` is worth evaluating only for continuous 24/7 clusters storing larger worlds — not a meaningful lever for ephemeral lab sessions.

---

## 6. Cost-Control Architecture & Operational Levers

### Run-Mode Cost Comparison (Gross Estimates, Pre-Credit)

| Operating Pattern | Estimated Hours / Month | Gross Monthly Estimate (at `~RM 0.68/hr`) | Notes |
| --- | ---: | ---: | --- |
| **Always-on 24×7** | `730 hr` | **`~RM 496/month`** | Dominated by GKE control plane (`~70.2%`) |
| **Evenings only (3 hr/day)** | `90 hr` | `~RM 61/month` | Requires automated teardown/restore workflow |
| **Ad-hoc lab / portfolio demos** | `~10 hr` | `~RM 7/month` | Current workflow: `bootstrap/` persistent + `apps/infra` destroyed when idle |

### Biggest Cost Levers (Ranked by Impact)

1. **Destroy-when-idle (`apps/` → `infra/`):** Keeping `bootstrap/` (`tfstate`, 90d `backups`, GitHub OIDC) permanently online costs virtually nothing while eliminating ~100% of hourly GKE/VM/LB spend between sessions.
2. **Spot VM (`e2-medium`):** Verified live under `PROVISIONING_MODEL: SPOT` (`asia-southeast1-b`, moved from `-a` after `GCE_STOCKOUT`). Keeps compute+IP at `~RM 0.115/hr` gross.
3. **FinOps-Driven DevSecOps Risk Acceptance (Phase 4):** Deliberately declined high-recurring-cost controls unsuitable for a low-traffic personal lab, documented inline via `#checkov:skip`:
   - No **Cloud NAT** (`CKV_GCP_25` / `CKV_GCP_64`) — avoids ongoing NAT gateway fees; nodes pull images directly.
   - No **VPC Flow Logs** (`CKV_GCP_26` / `CKV_GCP_61`) — avoids Cloud Logging ingestion fees.
   - No **GCS access logging buckets** (`CKV_GCP_62`) — avoids secondary log-storage buckets.
   - No **Dataplane V2 / NetworkPolicy** (`CKV_GCP_12`) — protects single `e2-medium` CPU/memory headroom.
   - No **backup bucket versioning** (`CKV_GCP_78`) — replaced with immutable UTC timestamp filenames + 90-day lifecycle deletion.

---

## 7. Pending Verification Items

To keep this document strictly grounded in verified data, the following items are tracked as open follow-ups:

- [ ] **Net billing after Savings / Credits:** Re-check Billing → Reports with **`Savings` enabled** across all projects to confirm whether `Zonal Kubernetes Clusters` and `Prometheus Samples Ingested` are offset to `RM 0.00` (and confirm no idle GKE clusters remain in the other 5 projects).
- [ ] **Spot vs. On-Demand public list-price table:** Unlink private custom pricing in the GCP Pricing Calculator and record public `asia-southeast1` rates for `e2-medium` On-Demand vs. Spot, `30GB pd-standard`, `10GB pd-balanced`, and regional Forwarding Rules.
- [ ] **Dec 24–25+ billing lag capture:** Append delayed billing entries from Phase 3–5 sessions if needed for a full-project total.
- [ ] **`Private Service Connect Partner Select End Point` attribution:** Confirm which specific GKE control-plane component produces this `3.41 hr` / `RM 0.14` (`6.4%`) charge.
- [ ] **Live metadata checks:** Record `gcloud compute addresses list` output (`EPHEMERAL` vs. static IP status) and `kubectl get storageclass standard-rwo -o yaml` confirming `pd-balanced`, `reclaimPolicy`, and `volumeBindingMode`.
- [ ] **Optional `pd-standard` PVC benchmark:** Evaluate whether a custom `pd-standard` StorageClass is worthwhile if the cluster transitions from ephemeral labs to 24×7 operation.
- [ ] **Reason for system-Pod baseline drop:** Investigate why 18 system Pods dropped from `736m` CPU (Phase 1/3) to `615m` CPU (Phase 5).