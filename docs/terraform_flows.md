[ 本地开发环境: Windows 11 + VS Code + WSL2 ]
  terraform / gcloud / kubectl / helm
                │
                │  (1) bootstrap 先用本地 terraform.tfstate
                ▼
┌──────────────────────────────────────────────────────┐
│ Layer 1: terraform/bootstrap/      [持久层 / 勿删]    │
│   State 位置: 本地 terraform.tfstate                  │
│   创建资源  : gs://sl-minetest-v2-tfstate (1 个桶)    │
└──────────────────────────────────────────────────────┘
                │
                │  后续两层把各自的 .tfstate 存进同一个桶
                │  (用不同 prefix 隔离，互不影响)
       ┌────────┴─────────────────────────┐
       ▼                                  ▼
┌──────────────────────────────┐  ┌──────────────────────────────┐
│ Layer 2: terraform/infra/    │  │ Layer 3: terraform/apps/     │
│ State: .../infra/state       │  │ State: .../apps/state        │
│ 负责 : API / VPC / 子网 /     │  │ 负责 : 读取集群信息 +         │
│        SA & IAM / GKE 集群 /  │  │        Helm 部署 world1      │
│        Spot 节点池 (13 项)    │  │        (1 个 release)        │
│ 生命周期: 不用时 destroy 省钱 │  │ 生命周期: 优先 destroy 省钱   │
└──────────────────────────────┘  └──────────────────────────────┘