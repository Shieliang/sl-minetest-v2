output "cluster_name" {
  description = "GKE cluster name"
  value       = google_container_cluster.primary.name
}

output "cluster_location" {
  description = "GKE cluster zone"
  value       = google_container_cluster.primary.location
}

output "cluster_endpoint" {
  description = "GKE API server endpoint"
  value       = google_container_cluster.primary.endpoint
}

output "node_service_account_email" {
  description = "Service account email attached to GKE nodes"
  value       = google_service_account.gke_nodes.email
}

output "get_credentials_command" {
  description = "Command to configure kubectl for this GKE cluster"
  value       = "gcloud container clusters get-credentials ${google_container_cluster.primary.name} --zone ${var.zone} --project ${var.project_id}"
}

output "backup_service_account_email" {
  description = "GCP Service Account email used by the backup CronJob via Workload Identity"
  value       = google_service_account.backup.email
}