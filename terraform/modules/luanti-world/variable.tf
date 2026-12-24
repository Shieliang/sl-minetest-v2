variable "name" {
  description = "Helm release name and Luanti world directory name (must match scripts/<world> convention)"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", var.name))
    error_message = "World name must be a lowercase DNS label (letters, digits, hyphens)."
  }
}

variable "namespace" {
  description = "Kubernetes namespace for the release"
  type        = string
}

variable "chart_path" {
  description = "Local path to the luanti-world Helm chart"
  type        = string
}

variable "create_namespace" {
  description = "Whether Helm should create the namespace (keep false when managed once by caller)"
  type        = bool
  default     = false
}

variable "server_name" {
  description = "In-game server display name"
  type        = string
}

variable "server_description" {
  description = "In-game server description"
  type        = string
}

variable "service_type" {
  description = "Kubernetes Service type (LoadBalancer or NodePort or ClusterIP)"
  type        = string
  default     = "LoadBalancer"
}

variable "service_port" {
  description = "External UDP port exposed for this world"
  type        = number

  validation {
    condition     = var.service_port >= 1 && var.service_port <= 65535
    error_message = "service_port must be between 1 and 65535."
  }
}

variable "node_port" {
  description = "Explicit NodePort (used only when service_type is NodePort)"
  type        = number
  default     = null
}

variable "storage_size" {
  description = "PersistentVolumeClaim size for world data"
  type        = string
  default     = "5Gi"
}

variable "storage_class_name" {
  description = "Kubernetes StorageClass name"
  type        = string
  default     = "standard-rwo"
}

variable "cpu_request" {
  description = "CPU request for the Luanti container (tuned for single e2-medium density)"
  type        = string
  default     = "50m"
}

variable "memory_request" {
  description = "Memory request for the Luanti container"
  type        = string
  default     = "256Mi"
}

variable "memory_limit" {
  description = "Memory limit for the Luanti container"
  type        = string
  default     = "768Mi"
}

variable "backup_enabled" {
  description = "Enable CronJob hot backup to GCS via Workload Identity"
  type        = bool
  default     = true
}

variable "backup_schedule" {
  description = "Cron schedule in UTC (stagger per world to avoid concurrent spikes)"
  type        = string
  default     = "0 20 * * *"
}

variable "backup_bucket" {
  description = "Target GCS bucket for backups"
  type        = string
  default     = ""
}

variable "backup_prefix" {
  description = "GCS object prefix (defaults to worlds/<name>)"
  type        = string
  default     = ""
}

variable "backup_gcp_service_account" {
  description = "GCP Service Account email bound via Workload Identity"
  type        = string
  default     = ""
}

variable "timeout" {
  description = "Helm release wait timeout in seconds"
  type        = number
  default     = 600
}