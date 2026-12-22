本地 .tf 代码 + .tfvars          GCS Remote State (.tfstate)
  (期望状态 Desired State)          (账本 Known State)
            │                                  │
            └───────────────┬──────────────────┘
                            ▼
  [1] terraform init
        - 下载 Provider 插件 (google / helm) 到 .terraform/
        - 连接 backend "gcs" (初始化状态桶和 prefix)
                            │
                            ▼
  [2] terraform fmt  /  terraform validate      (纯本地，不连云端，不花钱)
        - fmt      : 自动整理缩进格式
        - validate : 检查语法、变量引用、字段合法性
                            │
                            ▼
  [3] terraform plan                            (只读对比，零改动，零费用)
        - Refresh: 查 GCP 云端现状，对比 .tfstate 账本
        - Diff   : 对比 代码 vs 现状，算出 + 创建 / ~ 修改 / - 销毁
                            │
                            ▼
  [4] terraform apply                           (真正动云端，开始计费)
        - 按依赖图调用 GCP / K8s API 创建或修改资源
        - 完成后把真实 ID / IP / 属性写回 GCS 的 .tfstate
        - 打印 outputs.tf 里定义的交接信息
                            │
                            ▼
  [5] terraform destroy                         (收工清场，停止扣费)
        - 按 apply 的严格逆序删除本层记录的资源
        - 不会删除其他层，也不会删 disable_on_destroy=false 的 API
        - 注意: Helm 卸载默认不删 PVC，需在删 infra 前手动 delete pvc