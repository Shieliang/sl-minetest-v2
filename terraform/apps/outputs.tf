output "namespace" {
  description = "Kubernetes namespace where Luanti worlds are deployed"
  value       = kubernetes_namespace.luanti.metadata[0].name
}

output "worlds" {
  description = "Deployed Luanti worlds and their UDP ports / backup prefixes"
  value = {
    for k, m in module.worlds : k => {
      release_name  = m.release_name
      service_port  = m.service_port
      backup_prefix = m.backup_prefix
    }
  }
}

output "check_services_command" {
  description = "Command to check external UDP LoadBalancer IPs for all worlds"
  value       = "kubectl get svc -n ${kubernetes_namespace.luanti.metadata[0].name}"
}