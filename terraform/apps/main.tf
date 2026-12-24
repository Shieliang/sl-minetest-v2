# 读取当前 GCP 认证 token 和已有 GKE 集群信息
data "google_client_config" "default" {}

data "google_container_cluster" "primary" {
  name     = var.cluster_name
  location = var.zone
  project  = var.project_id
}

# 统一创建一次 namespace，避免 for_each 并发部署时产生竞态
resource "kubernetes_namespace" "luanti" {
  metadata {
    name = var.namespace
  }
}

# 使用可复用模块 + for_each 部署多个独立世界
module "worlds" {
  source   = "../modules/luanti-world"
  for_each = var.worlds

  name                       = each.key
  namespace                  = kubernetes_namespace.luanti.metadata[0].name
  chart_path                 = "${path.module}/../../charts/luanti-world"
  create_namespace           = false
  server_name                = each.value.server_name
  server_description         = each.value.server_description
  service_type               = each.value.service_type
  service_port               = each.value.port
  storage_size               = each.value.storage_size
  storage_class_name         = each.value.storage_class_name
  cpu_request                = each.value.cpu_request
  memory_request             = each.value.memory_request
  memory_limit               = each.value.memory_limit
  backup_enabled             = each.value.backup_enabled
  backup_schedule            = each.value.backup_schedule
  backup_bucket              = var.backup_bucket
  backup_gcp_service_account = var.backup_gcp_service_account
}