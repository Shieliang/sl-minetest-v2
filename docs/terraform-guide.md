# Terraform 架构与文件说明（Luanti on GKE）

> 适用项目：`sl-minetest-v2`（GCP `asia-southeast1` / `asia-southeast1-b`）  
> 目标：把 Terraform 拆成 **3 个独立层**（`bootstrap` / `infra` / `apps`），控制变更影响范围并方便按需 `destroy` 节省 RM 200 credit。

---

## 标记图例

| 标记 | 含义 |
| :--- | :--- |
| `[会建资源]` | 执行 `terraform apply` 时会真正创建/修改/销毁云端或 K8s 资源 |
| `[仅读数据]` | 使用 `data` 块，只查询已有信息（不创建资源、不产生费用） |
| `[仅配置]` | 声明插件、后端、变量或输出，本身不直接创建资源 |
| `[勿提交 Git]` | 含项目真实参数、状态或临时插件，已被 `.gitignore` 忽略 |
| `[持久层-勿删]` | 长期保留的基础设施或状态存储，平时收工不要执行 `destroy` |
| `[派生资源]` | 不直接写在 Terraform 里，而是由 Helm / GKE 控制器自动生成 |

---

## 文件总览（速查表）

Terraform 在运行时会把**同一个文件夹里的所有 `.tf` 文件合并成一个整体读取**；拆成多个文件是为了职责清晰、方便维护。

| 文件名 | 常见标记 | 核心作用 |
| :--- | :--- | :--- |
| `versions.tf` | `[仅配置]` | 锁版本（Terraform / Provider）并配置 Provider 认证与目标项目 |
| `backend.tf` | `[仅配置]` | 指定远程状态文件（`.tfstate`）存放的 GCS 桶和路径前缀 |
| `variables.tf` | `[仅配置]` | 声明允许外部传入的参数名称、类型、说明和默认值（类似填空题题干） |
| `terraform.tfvars` | `[仅配置]` `[勿提交 Git]` | 填入本项目的真实参数值（类似私人答卷） |
| `terraform.tfvars.example` | `[仅配置]` | 提交到 Git 的参数示例模板，方便他人克隆仓库后对照填写 |
| `main.tf` | `[会建资源]` / `[仅读数据]` | 核心图纸：真正定义要建哪些资源（`resource`）或读哪些信息（`data`） |
| `outputs.tf` | `[仅配置]` | 资源建好后打印关键结果（如桶名、集群名、连接指令） |
| `values/*.values.yaml` | `[仅配置]` | Helm Chart 的云端覆盖参数，交给 `helm_release` 使用 |

---

## Layer 1：`terraform/bootstrap/` `[持久层-勿删]`

> **作用**：先建用来存其他层“账本（`.tfstate`）”的 GCS Bucket。  
> **状态位置**：本地 `terraform.tfstate`（建桶之前还没有桶，只能先存本地）。  
> **收工动作**：**保留不动**（仅存几 KB 状态文件，几乎不花钱）。

### 文件说明

- **`versions.tf`** `[仅配置]`
  - 限制 Terraform `>= 1.6.0`、Provider `hashicorp/google >= 6.0`。
  - 配置 `provider "google"` 使用 `var.project_id` 与 `var.region`。
- **`variables.tf`** `[仅配置]`
  - 声明 `project_id`、`region`（默认 `asia-southeast1`）、`state_bucket_name`。
- **`main.tf`** `[会建资源]`（共 **1 个资源**）
  - `google_storage_bucket.tfstate`：创建 `sl-minetest-v2-tfstate` 桶。
    - `storage_class = "STANDARD"`、`location = "asia-southeast1"`
    - `uniform_bucket_level_access = true` + `public_access_prevention = "enforced"`（禁止公开访问，统一走 IAM）
    - `versioning.enabled = true` + `lifecycle_rule`（仅保留最近 10 个历史版本，防 state 误改可回滚）
    - `force_destroy = false`（防误执行 `destroy` 直接清空所有历史状态）
- **`outputs.tf`** `[仅配置]`
  - 输出 `tfstate_bucket_name` 和 `tfstate_bucket_url`。
- **`terraform.tfvars.example`** `[仅配置]` / **`terraform.tfvars`** `[勿提交 Git]`
  - 真实值：`project_id = "sl-minetest-v2"`、`state_bucket_name = "sl-minetest-v2-tfstate"`。

---

## Layer 2：`terraform/infra/`

> **作用**：创建 GCP 网络、最小权限节点身份、GKE Standard 单可用区集群与 Spot 节点池。  
> **状态位置**：`gs://sl-minetest-v2-tfstate` → `prefix = "infra/state"`。  
> **收工动作**：**执行 `terraform destroy`**（但必须在 `apps/` 销毁且 PVC 删除之后）。

### 文件说明

- **`versions.tf`** `[仅配置]`
  - 同 `bootstrap/`，声明 Terraform `>= 1.6.0`、`hashicorp/google >= 6.0` 与 `provider "google"`。
- **`backend.tf`** `[仅配置]`
  - 配置 `backend "gcs"`，指向 `sl-minetest-v2-tfstate` 的 `infra/state` 前缀（GCS 原生支持状态锁，防并发写坏）。
- **`variables.tf`** `[仅配置]`
  - 声明 `project_id`、`region`（默认 `asia-southeast1`）、`zone`（默认曾为 `asia-southeast1-a`，实际由 `terraform.tfvars` 覆盖为 `asia-southeast1-b`）、`cluster_name`（`luanti-gke`）、`machine_type`（`e2-medium`）、`node_disk_size_gb`（`30`）、`use_spot`（`true`）、`node_count`（`1`）。
- **`main.tf`** `[会建资源]`（共 **13 个资源**）
  1. **`google_project_service.apis`**（4 个）：启用 `compute.googleapis.com`、`container.googleapis.com`、`iam.googleapis.com`、`iamcredentials.googleapis.com`。设了 `disable_on_destroy = false`，销毁集群时**不会关掉 API**。
  2. **`google_compute_network.vpc`**（1 个）：自定义 VPC `luanti-gke-vpc`（关闭默认自动子网）。
  3. **`google_compute_subnetwork.subnet`**（1 个）：VPC-Native 子网 `luanti-gke-subnet`，划定 3 段互不冲突的 IP：
     - 节点主网段：`10.10.0.0/20`
     - Pod 副网段（`pods`）：`10.20.0.0/16`
     - Service 副网段（`services`）：`10.30.0.0/20`
  4. **`google_service_account.gke_nodes`**（1 个）：节点专用最小权限 SA `luanti-gke-node-sa@sl-minetest-v2.iam.gserviceaccount.com`，不用默认的宽权限 Compute Engine SA。
  5. **`google_project_iam_member.gke_node_roles`**（4 个）：仅给上述 SA 绑定 `logging.logWriter`、`monitoring.metricWriter`、`monitoring.viewer`、`stackdriver.resourceMetadata.writer`。
  6. **`google_container_cluster.primary`**（1 个）：GKE Standard 单可用区控制平面 `luanti-gke`（`asia-southeast1-b`、`REGULAR` 通道、`deletion_protection = false`、Workload Identity 池 `sl-minetest-v2.svc.id.goog`）。已移除旧写法 `remove_default_node_pool = true` 与 `initial_node_count = 1`，避免绕道创建临时 `default-pool`。
  7. **`google_container_node_pool.primary_nodes`**（1 个）：独立节点池 `luanti-gke-pool`（1 × `e2-medium`、`30GB pd-standard`、`spot = true`、`GKE_METADATA`、`enable_secure_boot = true`、开启自动修复与自动升级）。
- **`outputs.tf`** `[仅配置]`
  - 输出 `cluster_location`、`cluster_name`、`get_credentials_command`、`node_service_account_email`。
- **`terraform.tfvars.example`** `[仅配置]` / **`terraform.tfvars`** `[勿提交 Git]`
  - `terraform.tfvars` 覆盖了 `project_id = "sl-minetest-v2"` 与 `zone = "asia-southeast1-b"`（避开 `-a` 可用区的 `GCE_STOCKOUT`）。

---

## Layer 3：`terraform/apps/`

> **作用**：连接已建好的 GKE 集群，调用自定义 Helm Chart（`charts/luanti-world`）部署游戏世界 `world1`。  
> **状态位置**：`gs://sl-minetest-v2-tfstate` → `prefix = "apps/state"`。  
> **收工动作**：**最先执行 `terraform destroy`**，随后趁集群还在运行手动 `kubectl delete pvc data-world1-0 -n luanti`。

### 文件说明

- **`versions.tf`** `[仅配置]`
  - 声明 `hashicorp/google >= 6.0` 和 `hashicorp/helm ~> 2.17`（锁定 2.x 稳定语法）。
  - 配置 `provider "helm"`：动态从下面的 `data` 块获取 GKE 控制平面地址、CA 证书与当前登录的 OAuth Token，不写死静态 `kubeconfig`。
- **`backend.tf`** `[仅配置]`
  - 配置 `backend "gcs"`，指向 `sl-minetest-v2-tfstate` 的 `apps/state` 前缀。
- **`variables.tf`** `[仅配置]`
  - 声明 `project_id`、`region`、`zone`（`asia-southeast1-b`）、`cluster_name`（`luanti-gke`）、`namespace`（`luanti`）。
- **`main.tf`** `[仅读数据]` + `[会建资源]`
  - `data.google_client_config.default` `[仅读数据]`：读取当前 GCP 凭证的临时 `access_token`。
  - `data.google_container_cluster.primary` `[仅读数据]`：读取 `infra/` 已建好的 `luanti-gke` 的 `endpoint` 与 `cluster_ca_certificate`。
  - `helm_release.world1` `[会建资源]`（Terraform 账本计 **1 个资源**）：调用 `../../charts/luanti-world`，在 `luanti` 命名空间安装 `world1`（`create_namespace = true`、`wait = true`、`timeout = 600`）。
    - **`[派生资源]`（由 Helm / GKE 自动生成）**：
      - K8s `Namespace`: `luanti`
      - K8s `ConfigMap`: `world1-config`（`minetest.conf`）
      - K8s `Service`: `world1`（`type: LoadBalancer`，UDP `30000`） → GCP 自动创建 **External Passthrough Network Load Balancer + 公网 IP**
      - K8s `StatefulSet`: `world1`（Pod `world1-0`，含 `install-game` initContainer + `luanti:5.18.1` 主容器）
      - K8s `PVC`: `data-world1-0`（`5Gi`、`standard-rwo`、`ReadWriteOnce`、`WaitForFirstConsumer`） → GCP 自动创建 **5Gi Persistent Disk**
- **`outputs.tf`** `[仅配置]`
  - 输出 `namespace`、`world1_release`、`check_service_command`。
- **`values/world1.values.yaml`** `[仅配置]`
  - 覆盖 Chart 默认值：`service.type: LoadBalancer`（`nodePort: null`）、`persistence.storageClassName: "standard-rwo"`，并将 `resources.requests.cpu` 调为 `100m`（适配单台 `e2-medium` 剩余约 `200m` 的可分配 CPU）。
- **`terraform.tfvars.example`** `[仅配置]` / **`terraform.tfvars`** `[勿提交 Git]`
  - `terraform.tfvars` 填写 `project_id = "sl-minetest-v2"`（若误留示例占位符会报 `403 CONSUMER_INVALID`）。

---

## 常用操作与防坑备忘

### 正常开机顺序（从下往上）
1. `bootstrap/`：已存在，跳过。
2. `terraform/infra/`：`terraform init` → `plan` → `apply`。
3. `terraform/apps/`：`terraform init` → `plan` → `apply`。
4. 连接集群：`gcloud container clusters get-credentials luanti-gke --zone asia-southeast1-b --project sl-minetest-v2`。

### 安全收工顺序（从上往下）
1. `terraform/apps/`：`terraform destroy`（卸载 Helm Release 与 LoadBalancer）。
2. **关键**：`kubectl delete pvc data-world1-0 -n luanti`（`helm uninstall` 默认保留 PVC，提前删除才能自动回收 5Gi 磁盘）。
3. `terraform/infra/`：`terraform destroy`（删除节点池、集群、SA/IAM、子网、VPC）。
4. 只读核查（全部应显示 `Listed 0 items.`）：
   ```bash
   gcloud container clusters list --project sl-minetest-v2
   gcloud compute instances list --project sl-minetest-v2
   gcloud compute disks list --project sl-minetest-v2
   gcloud compute forwarding-rules list --project sl-minetest-v2
   gcloud compute addresses list --project sl-minetest-v2
   ```

### 4 个核心保护参数（面试常问）
- `force_destroy = false`（`bootstrap` 桶）：防止误删存放所有远程状态的 GCS 桶。
- `disable_on_destroy = false`（`infra` API）：销毁集群时不关闭已启用的 GCP API。
- `deletion_protection = false`（`infra` GKE 集群）：允许按需 `terraform destroy` 释放费用（Provider v6+ 默认为 `true`）。
- `WaitForFirstConsumer`（`standard-rwo` StorageClass）：等 Pod 成功调度后再在同可用区建盘，排查 `Pending` 时先看 Pod 事件。