# k3s 生产部署

| 服务 | 地址 |
| --- | --- |
| 聊天端 | https://trpg-chat.guyuemochen.tech/ |
| 运营后台 | https://dashboard.trpg-chat.guyuemochen.tech/ |
| 桌面端下载 | https://trpg-chat.guyuemochen.tech/download/ |

本仓库的 `dev` 通过 Pull Request 合入 `main` 后，**Deploy to k3s** 会构建三个 `linux/amd64` 镜像、推送到 GHCR，随后通过 SSH 在 k3s 集群应用清单。部署使用本次构建的镜像摘要，等待工作负载就绪，再检查两个公网域名及下载页。需要重新部署当前生产版本时，也可以在 Actions 页从 `main` 手动运行。

两个域名解析到 k3s 的 `worker` 节点。该节点的宿主机 Nginx 终止 HTTPS，并以 ClusterIP 将请求转给集群中的聊天端及后台。前端 Nginx 将 `/api/` 转给 `backend`，将 `/ws` 转给 `realtime`。`realtime` 默认运行两个副本，可在 `deploy/k3s/workloads.yaml` 单独调整其副本数。

生产后端通过校验证书的 TLS 连接 `postgresql-ha` 中现有的 `app` 数据库，表放在 `trpg_chat` schema。`backend` 运行 Flyway 并持久化消息。两个服务通过 `redis-ha` 的三个 Sentinel 发现 Redis 主节点，使用 DB 15 存放在线状态和限流键。API 在提交 PostgreSQL 事务后通过 Redis Pub/Sub 发送实时通知。客户端重连时通过 HTTP API 补拉历史消息。

## 首次配置集群

在能以集群管理员身份运行 `kubectl` 的环境中，从仓库根目录执行：

```sh
kubectl create namespace trpg-chat --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f deploy/k3s/rbac.yaml
kubectl -n trpg-chat apply -f deploy/k3s/services.yaml
```

将 `deploy/k3s/runtime.env.example` 复制到仓库外的私有文件，填写 SMTP。需要初始化平台管理员时，填写邮箱与至少 10 个字符、最多 72 字节的密码。用填写好的文件创建 Kubernetes Secret：

```sh
kubectl -n trpg-chat create secret generic trpg-chat-config \
  --from-env-file=/path/to/trpg-chat-runtime.env
```

发布前，在现有 `app` 数据库创建 `trpg_chat` schema 和专用登录角色，并配置 `trpg-chat-storage`。部署工作流会先确认这个 Secret 存在，再更新生产 Pod。已有独立数据库的生产环境按[共享存储切换说明](migrate-storage.md)保留数据并切换。

为部署账号预建镜像拉取 Secret。GitHub Actions 会用 `GHCR_READ_TOKEN` 和 `GHCR_READ_USER` 更新该 Secret。已有正确配置时也可沿用集群中的 Secret：

```sh
kubectl -n trpg-chat create secret docker-registry ghcr-pull \
  --docker-server=ghcr.io --docker-username=placeholder --docker-password=placeholder
```

为 Actions 准备专用 SSH 账号，将 SSH 公钥放入该账号的 `authorized_keys`。在该账号下配置 `kubectl`，让它通过 `github-deploy` ServiceAccount 访问同一集群。保持 kubeconfig 仅该账号可读，凭据失效前更新。`rbac.yaml` 只授予部署 `trpg-chat` 所需的命名空间权限。可用 `kubectl auth can-i patch deployments -n trpg-chat` 检查账号能否部署。

## 首次配置公网入口

在两个域名均指向 `worker` 且公网可以访问该节点的 80 和 443 端口后，将 `configure-edge.sh` 和 `edge-nginx.conf` 复制到该节点的同一目录。在 `worker` 上以能查询 Service 并管理系统 Nginx 的账号执行：

```sh
bash configure-edge.sh your-acme-email@example.com
```

脚本用 Certbot 的 webroot 模式申请两个域名共用的证书，并添加独立的 Nginx 配置。已有 Certbot 账号时可以省略邮箱。证书续期由现有 `certbot.timer` 执行，续期成功后会重载 Nginx。若重新创建了聊天端或后台 Service，重新运行脚本同步新的 ClusterIP。

## 配置 GitHub Actions

在部署仓库创建 `production` Environment，配置以下 Secret 和变量：

| 类型 | 名称 | 值 |
| --- | --- | --- |
| Secret | `SOURCE_READ_TOKEN` | 对部署仓及四个私有子模块仓有 `Contents: read` 权限的 token。可放在仓库级供两个工作流共用。 |
| Secret | `K3S_SSH_KEY` | 专用 SSH 账号的私钥。 |
| Secret | `K3S_KNOWN_HOSTS` | 已核实指纹的服务器 `known_hosts` 记录。非默认端口使用 `[主机]:端口` 格式。 |
| Secret | `GHCR_READ_TOKEN` | 具有 `read:packages` 权限、可读取本仓库 GHCR 包的 classic PAT。已有可用的 `ghcr-pull` Secret 时可以省略。 |
| Variable | `K3S_HOST` | Actions runner 可访问的 SSH 主机。 |
| Variable | `K3S_USER` | 已配置集群权限的 SSH 账号。 |
| Variable | `K3S_PORT` | SSH 端口。默认 `22`。 |
| Variable | `GHCR_READ_USER` | `GHCR_READ_TOKEN` 所属的 GitHub 用户名。 |
| Variable | `DESKTOP_RELEASE_BASE_URL` | 可选。三平台 Release 的资产地址前缀，用于下一次网页镜像构建。 |
| Variable | `DESKTOP_DOWNLOAD_URL` | 可选。覆盖 macOS ZIP 下载地址。 |

## 发布桌面端

桌面端由 **Build desktop clients** 在 GitHub runner 上并行构建。macOS Apple Silicon 提供 ZIP，Windows x64 提供 EXE，Linux x64 提供 AppImage。生产集群只提供下载门户，浏览器直接向 GitHub 获取安装包。

从 `main` 运行工作流，默认的 `artifact` 模式将构建产物和校验文件保存 7 天。`private-release` 模式将三个安装包发布到私有部署仓的 `desktop-v<版本>` Release。该模式使用工作流自己的 GitHub Token，需要仓库允许使用 `contents: write` 权限。

面向访客公开下载可选择 `public-release`。在 `desktop-release` Environment 设置 `DESKTOP_RELEASE_REPOSITORY` 为公开下载仓的 `OWNER/REPO`，并配置仅对该仓库有 `Contents: write` 权限的 `DESKTOP_RELEASE_TOKEN`。两种 Release 模式均根据 Tauri 配置中的版本号发布，需要先更新桌面子模块版本才能发布下一版。

首次发布后将 `production` 的 `DESKTOP_RELEASE_BASE_URL` 设为 `https://github.com/OWNER/REPO/releases/latest/download`，其中 `OWNER/REPO` 是下载仓，然后运行一次网页部署。后续 Release 使用同一套资源名，门户会指向最新版本。私有 Release 需要登录有仓库访问权限的 GitHub 账号。当前 macOS 构建使用临时签名，尚未经过 Apple 公证。
