locals {
  effective_backup_prefix = var.backup_prefix != "" ? var.backup_prefix : "worlds/${var.name}"

  release_values = {
    worldName = var.name

    config = {
      server_name        = var.server_name
      server_description = var.server_description
    }

    service = {
      type     = var.service_type
      port     = var.service_port
      nodePort = var.service_type == "NodePort" ? var.node_port : null
    }

    persistence = {
      enabled          = true
      size             = var.storage_size
      storageClassName = var.storage_class_name
      accessModes      = ["ReadWriteOnce"]
    }

    resources = {
      requests = {
        cpu    = var.cpu_request
        memory = var.memory_request
      }
      limits = {
        memory = var.memory_limit
      }
    }

    backup = {
      enabled           = var.backup_enabled
      schedule          = var.backup_schedule
      bucket            = var.backup_bucket
      prefix            = local.effective_backup_prefix
      gcpServiceAccount = var.backup_gcp_service_account
    }
  }
}

resource "helm_release" "this" {
  name             = var.name
  namespace        = var.namespace
  create_namespace = var.create_namespace
  chart            = var.chart_path

  values = [
    yamlencode(local.release_values),
  ]

  wait    = true
  timeout = var.timeout
}