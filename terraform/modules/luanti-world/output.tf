output "release_name" {
  description = "Helm release name"
  value       = helm_release.this.name
}

output "namespace" {
  description = "Kubernetes namespace"
  value       = helm_release.this.namespace
}

output "service_port" {
  description = "External UDP port"
  value       = var.service_port
}

output "backup_prefix" {
  description = "GCS object prefix for world backups"
  value       = var.backup_enabled ? local.effective_backup_prefix : null
}