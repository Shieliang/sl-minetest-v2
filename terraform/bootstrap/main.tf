resource "google_storage_bucket" "tfstate" {
  #checkov:skip=CKV_GCP_62:Access logging bucket omitted to avoid extra storage cost in personal lab
  name                        = var.state_bucket_name
  location                    = var.region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  versioning {
    enabled = true
  }

  # 仅保留最近 10 个历史版本，避免旧状态文件无限堆积
  lifecycle_rule {
    condition {
      num_newer_versions = 10
      with_state         = "ARCHIVED"
    }
    action {
      type = "Delete"
    }
  }

  labels = {
    project    = "luanti-gke"
    layer      = "bootstrap"
    managed_by = "terraform"
  }
}

# 持久备份桶：保存 Luanti 世界 SQLite 热备份，独立于 infra/apps 生命周期
resource "google_storage_bucket" "backups" {
  #checkov:skip=CKV_GCP_62:Access logging bucket omitted to avoid extra storage cost in personal lab
  #checkov:skip=CKV_GCP_78:Uses immutable timestamped backup names with 90-day lifecycle deletion instead of versioning
  name                        = var.backup_bucket_name
  location                    = var.region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  lifecycle_rule {
    condition {
      age = var.backup_retention_days
    }
    action {
      type = "Delete"
    }
  }

  labels = {
    project    = "luanti-gke"
    layer      = "bootstrap"
    purpose    = "backups"
    managed_by = "terraform"
  }
}