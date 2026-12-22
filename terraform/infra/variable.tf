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
  description = "GCP Zone for the zonal GKE cluster"
  type        = string
  default     = "asia-southeast1-a"
}

variable "cluster_name" {
  description = "GKE cluster name"
  type        = string
  default     = "luanti-gke"
}

variable "machine_type" {
  description = "Machine type for GKE worker node"
  type        = string
  default     = "e2-medium"
}

variable "node_disk_size_gb" {
  description = "Boot disk size (GB) for each worker node"
  type        = number
  default     = 30
}

variable "use_spot" {
  description = "Use Spot VM to reduce credit usage (may be preempted)"
  type        = bool
  default     = true
}

variable "node_count" {
  description = "Number of nodes in the single-zone node pool"
  type        = number
  default     = 1
}