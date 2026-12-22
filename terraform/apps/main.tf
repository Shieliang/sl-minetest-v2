# 读取当前 GCP 认证 token 和已有 GKE 集群信息
data "google_client_config" "default" {}

data "google_container_cluster" "primary" {
  name     = var.cluster_name
  location = var.zone
  project  = var.project_id
}

# 使用自定义 Helm Chart 部署 world1
resource "helm_release" "world1" {
  name             = "world1"
  namespace        = var.namespace
  create_namespace = true
  chart            = "${path.module}/../../charts/luanti-world"

  values = [
    file("${path.module}/values/world1.values.yaml"),
  ]

  wait    = true
  timeout = 600
}