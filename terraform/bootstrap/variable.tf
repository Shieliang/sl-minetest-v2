variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "region" {
  description = "GCP Region for the state bucket"
  type        = string
  default     = "asia-southeast1"
}

variable "state_bucket_name" {
  description = "Globally unique GCS bucket name for Terraform remote state"
  type        = string
}

variable "backup_bucket_name" {
  description = "Globally unique GCS bucket name for Luanti world backups"
  type        = string
}

variable "backup_retention_days" {
  description = "Number of days to keep backup objects in GCS"
  type        = number
  default     = 14
}