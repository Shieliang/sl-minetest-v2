# 阶段 5：可观测性（Cloud Logging 日志指标 + Cloud Monitoring 仪表盘）
# 随 infra/ 一并创建与销毁，避免给单台 e2-medium 节点增加额外监控负载

resource "google_logging_metric" "backup_success" {
  name        = "luanti_backup_success"
  project     = var.project_id
  description = "Count of completed Luanti world backups uploaded to GCS"

  filter = <<-EOT
    resource.type="k8s_container"
    resource.labels.cluster_name="${var.cluster_name}"
    resource.labels.namespace_name="luanti"
    resource.labels.container_name="upload"
    textPayload:"Backup upload complete."
  EOT

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
    unit        = "1"
  }
}

resource "google_logging_metric" "server_errors" {
  name        = "luanti_server_errors"
  project     = var.project_id
  description = "Count of Luanti server ERROR log entries"

  filter = <<-EOT
    resource.type="k8s_container"
    resource.labels.cluster_name="${var.cluster_name}"
    resource.labels.namespace_name="luanti"
    resource.labels.container_name="luanti"
    textPayload:"ERROR["
  EOT

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
    unit        = "1"
  }
}

resource "google_monitoring_dashboard" "luanti" {
  project = var.project_id

  dashboard_json = jsonencode({
    displayName = "Luanti on GKE (${var.cluster_name})"
    gridLayout = {
      columns = "2"
      widgets = [
        {
          title = "Luanti Container CPU Usage (cores)"
          xyChart = {
            dataSets = [
              {
                plotType = "LINE"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "resource.type=\"k8s_container\" AND resource.labels.cluster_name=\"${var.cluster_name}\" AND resource.labels.namespace_name=\"luanti\" AND metric.type=\"kubernetes.io/container/cpu/core_usage_time\""
                    aggregation = {
                      alignmentPeriod    = "60s"
                      perSeriesAligner   = "ALIGN_RATE"
                      crossSeriesReducer = "REDUCE_SUM"
                      groupByFields      = ["resource.label.pod_name"]
                    }
                  }
                }
              }
            ]
            yAxis = {
              label = "cores"
              scale = "LINEAR"
            }
          }
        },
        {
          title = "Luanti Container Memory (Non-evictable Bytes)"
          xyChart = {
            dataSets = [
              {
                plotType = "LINE"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "resource.type=\"k8s_container\" AND resource.labels.cluster_name=\"${var.cluster_name}\" AND resource.labels.namespace_name=\"luanti\" AND metric.type=\"kubernetes.io/container/memory/used_bytes\" AND metric.labels.memory_type=\"non-evictable\""
                    aggregation = {
                      alignmentPeriod    = "60s"
                      perSeriesAligner   = "ALIGN_MEAN"
                      crossSeriesReducer = "REDUCE_SUM"
                      groupByFields      = ["resource.label.pod_name"]
                    }
                  }
                }
              }
            ]
            yAxis = {
              label = "bytes"
              scale = "LINEAR"
            }
          }
        },
        {
          title = "Node CPU Allocatable Utilization"
          xyChart = {
            dataSets = [
              {
                plotType = "LINE"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "resource.type=\"k8s_node\" AND resource.labels.cluster_name=\"${var.cluster_name}\" AND metric.type=\"kubernetes.io/node/cpu/allocatable_utilization\""
                    aggregation = {
                      alignmentPeriod  = "60s"
                      perSeriesAligner = "ALIGN_MEAN"
                    }
                  }
                }
              }
            ]
            yAxis = {
              label = "utilization"
              scale = "LINEAR"
            }
          }
        },
        {
          title = "Luanti Container Restarts (per 5m)"
          xyChart = {
            dataSets = [
              {
                plotType = "STACKED_BAR"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "resource.type=\"k8s_container\" AND resource.labels.cluster_name=\"${var.cluster_name}\" AND resource.labels.namespace_name=\"luanti\" AND metric.type=\"kubernetes.io/container/restart_count\""
                    aggregation = {
                      alignmentPeriod    = "300s"
                      perSeriesAligner   = "ALIGN_DELTA"
                      crossSeriesReducer = "REDUCE_SUM"
                      groupByFields      = ["resource.label.pod_name"]
                    }
                  }
                }
              }
            ]
            yAxis = {
              label = "restarts"
              scale = "LINEAR"
            }
          }
        },
        {
          title = "Backup Upload Success (Log Metric)"
          xyChart = {
            dataSets = [
              {
                plotType = "STACKED_BAR"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "resource.type=\"k8s_container\" AND resource.labels.cluster_name=\"${var.cluster_name}\" AND resource.labels.namespace_name=\"luanti\" AND metric.type=\"logging.googleapis.com/user/${google_logging_metric.backup_success.name}\""
                    aggregation = {
                      alignmentPeriod    = "300s"
                      perSeriesAligner   = "ALIGN_SUM"
                      crossSeriesReducer = "REDUCE_SUM"
                    }
                  }
                }
              }
            ]
            yAxis = {
              label = "count"
              scale = "LINEAR"
            }
          }
        },
        {
          title = "Luanti Server Errors (Log Metric)"
          xyChart = {
            dataSets = [
              {
                plotType = "STACKED_BAR"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "resource.type=\"k8s_container\" AND resource.labels.cluster_name=\"${var.cluster_name}\" AND resource.labels.namespace_name=\"luanti\" AND metric.type=\"logging.googleapis.com/user/${google_logging_metric.server_errors.name}\""
                    aggregation = {
                      alignmentPeriod    = "300s"
                      perSeriesAligner   = "ALIGN_SUM"
                      crossSeriesReducer = "REDUCE_SUM"
                    }
                  }
                }
              }
            ]
            yAxis = {
              label = "count"
              scale = "LINEAR"
            }
          }
        }
      ]
    }
  })

  depends_on = [
    google_logging_metric.backup_success,
    google_logging_metric.server_errors,
  ]
}