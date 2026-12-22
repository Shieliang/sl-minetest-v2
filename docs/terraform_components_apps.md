data.google_client_config.default ──► 当前 GCP 登录 Token
  data.google_container_cluster.primary ► 读取 luanti-gke 的 Endpoint + CA 证书
          │                                    │
          └──────────────┬─────────────────────┘
                         ▼
                provider "helm" (连上 GKE API Server)
                         │
                         ▼
                resource "helm_release" "world1"
                读取: ../../charts/luanti-world + values/world1.values.yaml
                         │
                         ▼  (由 Helm 在 K8s 集群内实际创建以下资源)
        ┌────────────────┼────────────────┬────────────────────┐
        ▼                ▼                ▼                    ▼
  Namespace        ConfigMap         Service              StatefulSet
  luanti           world1-config     world1               world1 (Pod: world1-0)
                   (minetest.conf)   (LoadBalancer)       - init: install-game
                                     UDP 30000            - app : luanti 5.18.1
                                          │                    │
                                          ▼                    ▼
                                   GCP 自动派生:          PVC: data-world1-0
                                   External Passthrough   (5Gi, standard-rwo)
                                   Network LB + 公网 IP        │
                                                               ▼
                                                        GCP 自动派生:
                                                        5Gi Persistent Disk
                                                        (销毁集群前需手动删 PVC)