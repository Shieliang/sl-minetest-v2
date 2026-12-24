variable "github_repository" {
  description = "GitHub repository in exact 'Owner/repo' format (case-sensitive)"
  type        = string
}

# 1. 启用 STS API（GitHub OIDC 换取 GCP 短期 token 必需）
# 注：iam.googleapis.com 与 iamcredentials.googleapis.com 已由 terraform/infra 纳管且 disable_on_destroy = false
resource "google_project_service" "oidc_apis" {
  for_each = toset([
    "sts.googleapis.com",
  ])

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# 2. Workload Identity Pool & GitHub OIDC Provider（零静态 JSON 密钥）
resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github-actions-pool"
  display_name              = "GitHub Actions Pool"
  description               = "OIDC identity pool for GitHub Actions CI"

  depends_on = [google_project_service.oidc_apis]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  #checkov:skip=CKV_GCP_125:Locked to exact case-sensitive Owner/repo via var.github_repository; ref restriction omitted so PR branches can run read-only plan
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-provider"
  display_name                       = "GitHub OIDC Provider"

  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.actor"      = "assertion.actor"
    "attribute.repository" = "assertion.repository"
  }

  # 精确匹配仓库（区分大小写），防止其他仓库换取凭证
  attribute_condition = "assertion.repository == \"${var.github_repository}\""

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

# 3. CI 专用最小权限 Service Account（仅用于只读 terraform plan）
resource "google_service_account" "github_ci" {
  account_id   = "github-actions-ci"
  display_name = "GitHub Actions CI (read-only plan)"

  depends_on = [google_project_service.oidc_apis]
}

resource "google_service_account_iam_member" "github_ci_wif" {
  service_account_id = google_service_account.github_ci.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/${var.github_repository}"
}

# 4. 最小只读权限：读取项目资源与 IAM 策略 + 仅读 tfstate 桶（不碰 backups 桶）
resource "google_project_iam_member" "github_ci_readonly" {
  #checkov:skip=CKV_GCP_117:Read-only CI plan SA (zero write access); splitting into granular predefined viewer roles tracked as follow-up
  for_each = toset([
    "roles/viewer",
    "roles/iam.securityReviewer",
  ])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.github_ci.email}"
}

resource "google_storage_bucket_iam_member" "github_ci_tfstate_reader" {
  bucket = google_storage_bucket.tfstate.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.github_ci.email}"
}

output "github_wif_provider_name" {
  description = "Full resource name of the Workload Identity Pool Provider (GitHub var: GCP_WIF_PROVIDER)"
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "github_ci_service_account_email" {
  description = "CI Service Account email for OIDC auth (GitHub var: GCP_CI_SERVICE_ACCOUNT)"
  value       = google_service_account.github_ci.email
}