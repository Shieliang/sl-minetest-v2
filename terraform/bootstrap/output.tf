output "tfstate_bucket_name" {
  description = "GCS bucket name used for Terraform remote state"
  value       = google_storage_bucket.tfstate.name
}

output "tfstate_bucket_url" {
  description = "GCS bucket URL"
  value       = google_storage_bucket.tfstate.url
}