# Luanti on EKS — 常用指令手册

## 1. 本地集群管理（kind）

| 作用 | 指令 |
| :--- | :--- |
| 创建本地集群 | `kind create cluster --config local/kind-config.yaml` |
| 查看所有 kind 集群 | `kind get clusters` |
| 删除本地集群（释放内存） | `kind delete cluster --name luanti` |
| 确认当前 kubectl 指向 | `kubectl config current-context` |
| 切换回 luanti 本地集群 | `kubectl config use-context kind-luanti` |
| 查看节点状态 | `kubectl get nodes` |

---

## 2. 镜像核对与调试（Docker）

| 作用 | 指令 |
| :--- | :--- |
| 拉取指定版本镜像 | `docker pull ghcr.io/luanti-org/luanti:5.18.1` |
| 查看启动入口与运行用户 | `docker inspect --format='Entrypoint: {{.Config.Entrypoint}} \| Cmd: {{.Config.Cmd}} \| User: {{.Config.User}}' ghcr.io/luanti-org/luanti:5.18.1` |
| 检查镜像运行用户的 UID/GID | `docker run --rm --entrypoint id ghcr.io/luanti-org/luanti:5.18.1` |
| 临时进入镜像排查目录 | `docker run --rm -it --entrypoint sh ghcr.io/luanti-org/luanti:5.18.1` |
| 查看本地已有镜像 | `docker images` |
| 清理无用镜像/缓存 | `docker system prune -f` |

---

## 3. 应用部署与模板检查（Helm）

| 作用 | 指令 |
| :--- | :--- |
| 检查 Chart 语法 | `helm lint ./charts/luanti-world` |
| 预览渲染后的 YAML | `helm template world1 ./charts/luanti-world -f ./local/world1.values.yaml` |
| 部署或升级 world1 | `helm upgrade --install world1 ./charts/luanti-world -f ./local/world1.values.yaml` |
| 部署或升级 world2 | `helm upgrade --install world2 ./charts/luanti-world -f ./local/world2.values.yaml` |
| 查看已部署的 Release | `helm list` |
| 查看某个 Release 的升级历史 | `helm history world1` |
| 回滚到指定版本（如第 2 版） | `helm rollback world1 2` |
| 卸载某个世界 | `helm uninstall world1` |

---

## 4. Pod / 存储 / 网络运维（kubectl）

### 日常查看

```bash
# 一次性查看 Pod、PVC 和 Service
kubectl get pods,pvc,svc

# 实时监控 Pod 状态变化（Ctrl+C 退出）
kubectl get pods -w

# 查看 StatefulSet 是否已应用最新 initContainer
kubectl get statefulset world1 -o jsonpath='{.spec.template.spec.initContainers[*].name}{"\n"}'
```

### 日志排查

```bash
# 查看 initContainer（下载游戏包）的日志
kubectl logs world1-0 -c install-game

# 查看主容器（Luanti 服务端）最新 30 行日志
kubectl logs world1-0 -c luanti --tail=30

# 实时追踪主容器日志（Ctrl+C 退出）
kubectl logs -f world1-0 -c luanti

# 查看容器上一次崩溃前的日志
kubectl logs world1-0 -c luanti --previous --tail=40
```

### 详情、交互与测试

```bash
# 查看 Pod 事件与报错详情（最常用，看末尾 25 行）
kubectl describe pod world1-0 | tail -n 25

# 进入运行中的 Pod 检查目录或文件权限
kubectl exec -it world1-0 -c luanti -- sh

# 删除 Pod 触发重建（测试 PVC 持久化）
kubectl delete pod world1-0

# 查看 PVC 列表（注意：helm uninstall 默认不会自动删 PVC）
kubectl get pvc

# 手动删除 PVC（会清空存档！慎用）
kubectl delete pvc data-world1-0
```

---

## 5. Git 提交速查

```bash
# 查看当前改动
git status

# 暂存所有改动并提交
git add .
git commit -m "chore: update luanti-world helm chart"

# 查看最近提交记录
git log --oneline -n 10
```

---

## 6. 常见故障速查表

| 现象 | 第一时间跑的指令 | 常见原因 |
| :--- | :--- | :--- |
| `helm lint` 报 `no such file or directory` | `ls -la` / `pwd` | 当前终端目录不对（可能多套了一层目录） |
| Pod 卡在 `Init:0/1` | `kubectl logs <pod> -c install-game` | `initContainer` 下载游戏包失败或网络超时 |
| Pod `CrashLoopBackOff` / `Error` | `kubectl logs <pod> -c luanti --tail=40` | 缺少游戏包、配置参数错误或权限问题 |
| `Permission denied`（写 `debug.txt` 失败） | `kubectl exec -it <pod> -- ls -la /var/lib/minetest` | 目录属主不是 `30000:30000` |
| 修改了 Chart 但 Pod 没变化 | `helm template ... \| grep -A 5 initContainers` | 文件未保存，或忘了执行 `helm upgrade` |
| `Pending` 且事件提示无节点可用 | `kubectl describe pod <pod> \| tail -n 20` | 节点还没 `Ready`、PVC 未绑定或资源不足 |
