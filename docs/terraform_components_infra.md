apply 方向 (从上往下建)                  destroy 方向 (从下往上拆)
  ─────────────────────                  ─────────────────────

  [1] google_project_service.apis (x4)   <-- disable_on_destroy = false
        compute / container / iam /          (销毁时保留 API，不关闭)
        iamcredentials
          │
          ├──────────────────────────┐
          ▼                          ▼
  [2] google_compute_network.vpc    [4] google_service_account.gke_nodes
        (luanti-gke-vpc)                  (luanti-gke-node-sa)
          │                                  │
          ▼                                  ▼
  [3] google_compute_subnetwork     [5] google_project_iam_member
        .subnet (VPC-Native)              .gke_node_roles (x4 最小权限)
        - Node: 10.10.0.0/20                 - logging.logWriter
        - Pods: 10.20.0.0/16                 - monitoring.metricWriter
        - Svc : 10.30.0.0/20                 - monitoring.viewer
          │                                  - stackdriver.resourceMetadata.writer
          │                                  │
          ▼                                  │
  [6] google_container_cluster.primary       │
        (luanti-gke, asia-southeast1-b)      │
        - 无临时 default-pool                │
        - Workload Identity 已开启           │
        - deletion_protection = false        │
          │                                  │
          └──────────────────┬───────────────┘
                             ▼
  [7] google_container_node_pool.primary_nodes
        (luanti-gke-pool: 1 x e2-medium Spot, 30GB pd-standard)