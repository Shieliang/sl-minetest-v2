# 1. 启用所需 GCP API（销毁集群时不关闭 API，避免影响其他层）
resource "google_project_service" "apis" {
  for_each = toset([
    "compute.googleapis.com",
    "container.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
  ])

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# 2. 自定义 VPC 与子网（VPC-native / IP Alias）
resource "google_compute_network" "vpc" {
  name                    = "${var.cluster_name}-vpc"
  auto_create_subnetworks = false

  depends_on = [google_project_service.apis]
}

resource "google_compute_subnetwork" "subnet" {
  name          = "${var.cluster_name}-subnet"
  region        = var.region
  network       = google_compute_network.vpc.id
  ip_cidr_range = "10.10.0.0/20"

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = "10.20.0.0/16"
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = "10.30.0.0/20"
  }
}

# 3. 节点专属 Service Account（最小权限原则）
resource "google_service_account" "gke_nodes" {
  account_id   = "${var.cluster_name}-node-sa"
  display_name = "GKE node pool service account for ${var.cluster_name}"

  depends_on = [google_project_service.apis]
}

resource "google_project_iam_member" "gke_node_roles" {
  for_each = toset([
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    "roles/monitoring.viewer",
    "roles/stackdriver.resourceMetadata.writer",
  ])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.gke_nodes.email}"
}

# 4. GKE Standard 单可用区集群
resource "google_container_cluster" "primary" {
  name     = var.cluster_name
  location = var.zone

  # 允许后续执行 terraform destroy 释放资源省 credit
  deletion_protection = false

  network         = google_compute_network.vpc.id
  subnetwork      = google_compute_subnetwork.subnet.id
  networking_mode = "VPC_NATIVE"

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  release_channel {
    channel = "REGULAR"
  }

  # 开启 Workload Identity Federation（后续 Pod 访问 GCS 备份用）
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  resource_labels = {
    project    = "luanti-gke"
    layer      = "infra"
    managed_by = "terraform"
  }

  depends_on = [google_project_service.apis]
}

# 5. 独立节点池
resource "google_container_node_pool" "primary_nodes" {
  name       = "${var.cluster_name}-pool"
  location   = var.zone
  cluster    = google_container_cluster.primary.id
  node_count = var.node_count

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type = var.machine_type
    disk_size_gb = var.node_disk_size_gb
    disk_type    = "pd-standard"
    spot         = var.use_spot

    service_account = google_service_account.gke_nodes.email
    oauth_scopes = [
      "https://www.googleapis.com/auth/cloud-platform",
    ]

    workload_metadata_config {
      mode = "GKE_METADATA"
    }

    shielded_instance_config {
      enable_secure_boot = true
    }

    labels = {
      project = "luanti-gke"
      role    = "game-server"
    }

    tags = ["gke-node", var.cluster_name]
  }

  depends_on = [google_project_iam_member.gke_node_roles]
}

# 6. 备份专用 Service Account（仅给 backup CronJob 使用，与节点 SA 和游戏容器隔离）
resource "google_service_account" "backup" {
  account_id   = "luanti-backup-sa"
  display_name = "Luanti backup CronJob service account"

  depends_on = [google_project_service.apis]
}

# 最小权限：只允许创建新备份对象，不能删除或覆盖旧快照
resource "google_storage_bucket_iam_member" "backup_bucket_creator" {
  bucket = var.backup_bucket_name
  role   = "roles/storage.objectCreator"
  member = "serviceAccount:${google_service_account.backup.email}"
}

# Workload Identity 绑定：允许指定的 K8s ServiceAccount 无密钥模拟备份 GSA
resource "google_service_account_iam_member" "backup_workload_identity" {
  for_each = toset(var.backup_k8s_sas)

  service_account_id = google_service_account.backup.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[${each.value}]"

  depends_on = [google_container_cluster.primary]
}

# 允许 gcloud storage cp 上传前检查目标对象是否存在（仍不授予 delete 权限）
resource "google_storage_bucket_iam_member" "backup_bucket_viewer" {
  bucket = var.backup_bucket_name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.backup.email}"
}