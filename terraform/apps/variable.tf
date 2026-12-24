variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "region" {
  description = "GCP Region"
  type        = string
  default     = "asia-southeast1"
}

variable "zone" {
  description = "GCP Zone where the GKE cluster runs"
  type        = string
  default     = "asia-southeast1-b"
}

variable "cluster_name" {
  description = "GKE cluster name created by the infra layer"
  type        = string
  default     = "luanti-gke"
}

variable "namespace" {
  description = "Kubernetes namespace for Luanti worlds"
  type        = string
  default     = "luanti"
}

variable "backup_bucket" {
  description = "Shared GCS bucket for world backups (managed in bootstrap)"
  type        = string
}

variable "backup_gcp_service_account" {
  description = "Shared GCP Service Account email for backup Workload Identity"
  type        = string
}

variable "worlds" {
  description = "Map of Luanti worlds to deploy (key is release name and world directory name)"
  type = map(object({
    server_name        = string
    server_description = string
    port               = number
    service_type       = optional(string, "LoadBalancer")
    storage_size       = optional(string, "5Gi")
    storage_class_name = optional(string, "standard-rwo")
    cpu_request        = optional(string, "50m")
    memory_request     = optional(string, "256Mi")
    memory_limit       = optional(string, "768Mi")
    backup_enabled     = optional(bool, true)
    backup_schedule    = optional(string, "0 20 * * *")
  }))

  validation {
    condition     = length(distinct([for w in values(var.worlds) : w.port])) == length(var.worlds)
    error_message = "Each world must use a unique UDP service port."
  }
}