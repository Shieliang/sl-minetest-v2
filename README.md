# luanti-eks

在 Kubernetes 上运行多个 Luanti（原 Minetest）世界：**一个世界 = 一个 StatefulSet + 一个 PVC + 一个 UDP Service**。

目前完成的是 **阶段 0：本地 kind 里跑两个世界**。之后会用 Terraform 搬到 EKS。

```
luanti-eks/
├── charts/luanti-world/        # Helm chart：一个 release 一个世界
│   ├── Chart.yaml
│   ├── values.yaml
│   └── templates/
│       ├── configmap.yaml      # minetest.conf
│       ├── service.yaml        # UDP Service
│       └── statefulset.yaml    # 服务端 + 数据卷
├── local/
│   ├── kind-config.yaml        # 把宿主机 UDP 30000/30001 转进 kind
│   ├── world1.values.yaml
│   └── world2.values.yaml
└── README.md
```

## 为什么不用 Ingress

Kubernetes Ingress 只处理 HTTP/HTTPS，Luanti 用的是 UDP，所以世界之间的分离靠的是 **不同的对外端口**：

| 世界 | 玩家连接 | Service 端口 | 容器端口 |
|---|---|---|---|
| world1 | `地址:30000` | 30000/UDP | 30000 |
| world2 | `地址:30001` | 30001/UDP | 30000 |

容器内部永远是 30000，区别只在 Service。

## 需要的工具

Docker Desktop（WSL2 后端）、`kind`、`kubectl`、`helm`。建议全部装在 WSL 里，在 VS Code 用 Remote - WSL 打开本目录。

## 部署前先核对三件事（我没能验证）

下面三项我只查到文档，没有在真实镜像上跑过。请先确认，不对就按结果调整 `values.yaml` / `statefulset.yaml`：

```bash
# 1. 镜像 tag 是否存在
docker pull ghcr.io/luanti-org/luanti:5.18.1

# 2. 镜像的启动方式和用户（chart 假设 ENTRYPOINT 是 luantiserver，只传参数）
docker inspect ghcr.io/luanti-org/luanti:5.18.1 \
  --format 'entrypoint={{json .Config.Entrypoint}} cmd={{json .Config.Cmd}} user={{.Config.User}}'

# 3. 镜像里有哪些游戏（chart 默认 gameId=minetest，即 Minetest Game）
docker run --rm ghcr.io/luanti-org/luanti:5.18.1 --gameid list
```

另外，`values.yaml` 里 `config:` 下的设置名（`creative_mode`、`enable_damage`、`server_announce`、`disallow_empty_password` 等）是凭记忆写的，请对照官方 settings 文档核对一遍。

## 部署

```bash
# 1. 建集群
kind create cluster --config local/kind-config.yaml

# 2. 先检查模板
helm lint charts/luanti-world -f local/world1.values.yaml
helm template world1 charts/luanti-world -f local/world1.values.yaml | less

# 3. 部署两个世界
helm install world1 charts/luanti-world -f local/world1.values.yaml
helm install world2 charts/luanti-world -f local/world2.values.yaml

# 4. 查看状态
kubectl get pods,svc,pvc
kubectl logs -f world1-0
```

## 验证清单

- [ ] Pod 变成 `Running`，日志里看到服务端启动并创建了世界
- [ ] Windows 上的 Luanti 5.18.1 客户端连 `localhost:30000` 能进入 world1，连 `localhost:30001` 能进入 world2
- [ ] 在 world1 放几个方块，然后 `kubectl delete pod world1-0`，Pod 重建后重新进入，方块还在（证明 PVC 持久化有效）
- [ ] 两个世界互不影响（在 world1 做的修改在 world2 看不到）
- [ ] 改 `config` 里的内容再 `helm upgrade`，Pod 会自动重启（chart 里用了 config checksum）

## 常见问题

- **连不上**：先排除 kind 的问题——直接用 `docker run --rm -p 30000:30000/udp ghcr.io/luanti-org/luanti:5.18.1`（可能还需要按镜像要求补参数）看能不能连。如果可以，说明是 kind / Docker Desktop 的 UDP 转发问题。我没有验证过 Windows 上 Docker Desktop 对 UDP 端口的转发是否稳定。注意 `kubectl port-forward` 不支持 UDP，不能用来测试。
- **版本不一致**：Luanti 客户端和服务端版本要一致。升级服务端前，先确认大家的客户端版本。
- **Pod 起不来，报权限错误**：多半是数据目录不可写，检查 `podSecurityContext.fsGroup` 以及镜像的运行用户。
- **模板里的 PVC 挂在 `/var/lib/minetest`**：如果镜像把游戏包放在这个目录下面，挂载会把它盖掉。第 3 项核对能发现这个问题。

## 清理

```bash
helm uninstall world1 world2
# PVC 不会随 helm uninstall 删除（StatefulSet 的行为），确定不要数据时再手动删：
kubectl delete pvc -l app.kubernetes.io/name=luanti-world
kind delete cluster --name luanti
```

## 管理员和玩家

- 在 `values.yaml` 的 `config` 里取消 `name:` 的注释并填入你的玩家名，这个玩家进入时会拥有全部权限（设置名请核对文档）。
- 新玩家第一次进入时设置密码，`disallow_empty_password` 会阻止空密码。
- 目前的“邀请制”只是：不公布到公开服务器列表，并只把地址给被邀请的人。真正的白名单我没有验证过 Luanti 内建是否支持，需要之后查文档或使用 mod。

## 之后的阶段

1. Terraform 建 VPC + EKS（S3 remote state）
2. EBS CSI、AWS Load Balancer Controller
3. Service 改成 `type: LoadBalancer`，NLB 的 UDP 健康检查要用 TCP 探测另一个端口（例如 sidecar）
4. Terraform `for_each` + `helm_release` 部署多个世界
5. GitHub Actions（OIDC）+ tfsec/Checkov
6. 监控与备份（SQLite 用 `VACUUM INTO` 做一致性备份）
7. 共用 NLB、成本优化
