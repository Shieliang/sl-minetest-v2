output "namespace" {
  description = "Kubernetes namespace where Luanti is deployed"
  value       = helm_release.world1.namespace
}

output "world1_release" {
  description = "Helm release name for world1"
  value       = helm_release.world1.name
}

output "check_service_command" {
  description = "Command to check the external UDP LoadBalancer IP for world1"
  value       = "kubectl get svc world1 -n ${var.namespace}"
}