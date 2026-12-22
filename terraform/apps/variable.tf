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