# k3s 生产部署

| 服务 | 地址 |
| --- | --- |
| 聊天端 | https://trpg-chat.guyuemochen.tech/ |
| 运营后台 | https://dashboard.trpg-chat.guyuemochen.tech/ |
| 桌面端下载 | https://trpg-chat.guyuemochen.tech/download/ |

部署仓的发布 PR 从 `dev` 合入 `main` 后，GitHub Actions 的 **Deploy production** 工作流调用 `deploy/local-release.sh production <PR编号>`。脚本核对 PR 的合并提交与当前 `main`，按固定版本构建五个镜像并推送 GHCR，检查维护公告，再等待 API、实时分片、通知和前端依次滚动就绪，最后检查公网入口。如需重试，在 Actions 重新运行该 PR 的部署；也可以在指定发布机运行相同命令，等 Actions 部署结束后再开始。

两个域名解析到 k3s 的 `worker` 节点。该节点的宿主机 Nginx 终止 HTTPS，并以 ClusterIP 将请求转给集群中的聊天端及后台。前端 Nginx 将 `/api/` 转给 `backend`，将 SSE `/events` 转给独立的 `realtime`，并为仍在运行的旧客户端保留 `/ws`。SSE 禁用响应缓冲。`realtime` 默认运行两个副本，可在 `deploy/k3s/workloads.yaml` 单独调整其副本数。

生产后端通过校验证书的 TLS 连接 `postgresql-ha` 中现有的 `app` 数据库，表放在 `trpg_chat` schema。`backend` 运行 Flyway 并持久化消息。两个服务通过 `redis-ha` 的三个 Sentinel 发现 Redis 主节点，使用 DB 15 存放在线状态和限流键。API 在提交 PostgreSQL 事务后通过 Redis Pub/Sub 发送实时通知。客户端重连时通过 HTTP API 补拉历史消息。

## 需要中断时的发布

常规更新保留 PostgreSQL 登录会话，客户端会在实时连接切换时重连并补读。发布时检查数据库迁移与新旧代码的兼容性。变更确实需要停服、暂停写入或中断用户操作时，由平台管理员先在运营后台的「全服通知」填写影响、时间及对应版本，再在发布 PR 添加 `maintenance:<版本>` 标签。部署在应用清单前检查对应公告已展示至少 1 分钟且仍有效至少 15 分钟。公告功能需先随兼容的正常版本上线，更新后的聊天客户端才可以接收全服通知。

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

发布前，在现有 `app` 数据库创建 `trpg_chat` schema 和专用登录角色，并配置 `trpg-chat-storage`。部署脚本会先确认这个 Secret 存在，再更新生产 Pod。已有独立数据库的生产环境按[共享存储切换说明](migrate-storage.md)保留数据并切换。

为部署账号预建镜像拉取 Secret。发布脚本会用 `GHCR_READ_TOKEN` 和 `GHCR_READ_USER` 更新该 Secret。已有正确配置时也可沿用集群中的 Secret：

```sh
kubectl -n trpg-chat create secret docker-registry ghcr-pull \
  --docker-server=ghcr.io --docker-username=placeholder --docker-password=placeholder
```

为发布机准备专用 SSH 账号，将 SSH 公钥放入该账号的 `authorized_keys`。在该账号下配置 `kubectl`，让它通过 `github-deploy` ServiceAccount 访问同一集群。保持 kubeconfig 仅该账号可读，凭据失效前更新。`rbac.yaml` 只授予部署 `trpg-chat` 所需的命名空间权限。可用 `kubectl auth can-i patch deployments -n trpg-chat` 检查账号能否部署。

## 首次配置公网入口

在两个域名均指向 `worker` 且公网可以访问该节点的 80 和 443 端口后，将 `configure-edge.sh` 和 `edge-nginx.conf` 复制到该节点的同一目录。在 `worker` 上以能查询 Service 并管理系统 Nginx 的账号执行：

```sh
bash configure-edge.sh your-acme-email@example.com
```

脚本用 Certbot 的 webroot 模式申请两个域名共用的证书，并添加独立的 Nginx 配置。已有 Certbot 账号时可以省略邮箱。证书续期由现有 `certbot.timer` 执行，续期成功后会重载 Nginx。若重新创建了聊天端或后台 Service，重新运行脚本同步新的 ClusterIP。

首次启用登录 IP 记录时，在应用滚动发布前用新版模板重新运行入口脚本。入口脚本读取同命名空间的 `trpg-chat-config`，并在 `TRPG_PROXY_KEY` 缺失时生成并保存密钥。运行脚本所用的 Kubernetes 账号必须能读取该 Secret，并在首次生成时能更新它。生产站和测试站各自使用独立的密钥。如果应用先完成了滚动发布，请在配置入口后重新滚动 `backend`、`chat` 和 `admin`，让 Pod 加载密钥。各层配置完成后，后端即可记录公网入口收到的登录 IP。滚动更新途中会记录当时可验证的连接地址。

首次发布跑团频道时，用该发布版本的入口模板重新运行此脚本，以启用跑团资料的 8 MiB 单文件上传。开始配置角色和频道权限前，确认 API 和实时服务均完成更新。启用频道权限规则后，回滚也要使用支持该规则的 API 和实时服务版本。

## 生产日志归档

日志归档随部署仓发布，在集群管理员的 kubeconfig 下，从已发布的部署仓版本安装或更新：

```sh
kubectl apply -k deploy/k3s/logging
kubectl -n trpg-chat-logs rollout status deploy/loki --timeout=5m
kubectl -n trpg-chat-logs rollout status daemonset/fluent-bit --timeout=5m
```

Fluent Bit 在各节点读取 `trpg-chat` 的 HTTP 后端、实时分片和通知服务的容器日志。各节点保留读取位置和最多 256 MiB 待发送数据。Loki 在 `kvm-main` 的本地 PVC 上保留 7 天日志，应用 Pod 替换后仍可查询。PVC 依赖该节点的磁盘，`local-path` 的 15 GiB 申请值没有磁盘配额效力。节点或卷丢失会影响归档可用性和历史数据。Loki 只配置了集群内 Service，入站策略仅允许采集 Pod 访问。

用户报错时，记录发生时间，以及浏览器开发者工具 → 网络 → 对应 HTTP 响应里的 `X-Request-ID`。HTTP 后端每次生成一个新 ID，访问日志记录方法、路由模板、状态码和耗时。未处理异常使用同一 ID 记录异常类型和代码位置。

在有权限的终端打开仅本机可访问的查询连接：

```sh
kubectl -n trpg-chat-logs port-forward --address localhost svc/loki 3100:3100
```

在另一终端替换实际的请求 ID，按故障时间调整查询的时间范围：

```sh
request_id='替换成响应头里的 UUID'
curl --fail --silent --show-error --get http://127.0.0.1:3100/loki/api/v1/query_range \
  --data-urlencode "query={namespace=\"trpg-chat\",pod=~\"backend-.*\"} |= \"request_id=${request_id}\"" \
  --data-urlencode 'since=2h' \
  --data-urlencode 'limit=100' | jq -r '.data.result[].values[][1]'
```

发布后可打开未登录的 `/api/auth/me`，用响应头中的 ID 运行同一查询，确认能查到状态码为 401 的记录。流式发送有延迟，首次查询为空时可等待几秒重试。

## 配置正式站部署

GitHub 仓库的 `production` Environment 只允许 `main` 部署，在该 Environment 配置以下变量和 SSH Secret。`GHCR_READ_TOKEN` 可沿用仓库 Secret。SSH 私钥和 known_hosts 变量传入文件内容。

| 类型 | 名称 | 值 |
| --- | --- | --- |
| Secret | `K3S_SSH_KEY` | 专用 SSH 账号的私钥。 |
| Secret | `K3S_KNOWN_HOSTS` | 已核实指纹的服务器 `known_hosts` 记录。非默认端口使用 `[主机]:端口` 格式。 |
| Secret | `GHCR_READ_TOKEN` | 具有 `read:packages` 权限、可读取本仓库 GHCR 包的 classic PAT。已有可用的 `ghcr-pull` Secret 时可以省略。 |
| Variable | `K3S_HOST` | 发布机可访问的 SSH 主机。 |
| Variable | `K3S_USER` | 已配置集群权限的 SSH 账号。 |
| Variable | `K3S_PORT` | SSH 端口。默认 `22`。 |
| Variable | `GHCR_READ_USER` | `GHCR_READ_TOKEN` 所属的 GitHub 用户名。 |
| Variable | `DESKTOP_RELEASE_BASE_URL` | 可选。三平台 Release 的资产地址前缀，用于下一次网页镜像构建。默认使用 `trpg-chat/trpg-chat-desktop-client`。 |
| Variable | `DESKTOP_DOWNLOAD_URL` | 可选。覆盖 macOS ZIP 下载地址。 |

手动发布时，在指定 Linux 或 macOS 发布机安装 Bash、Git、GitHub CLI、Docker Buildx（支持 linux/amd64）、kubectl、jq、curl、OpenSSH 和 Python 3。脚本通过 flock 串行化同一台机器的发布。将上述配置作为环境变量提供给发布进程，使用 `gh` 登录能读取发布 PR 的账号，并用具有 `write:packages` 权限的账号执行 `docker login ghcr.io`。

## 发布桌面端

桌面端由 **Build desktop clients** 在 GitHub runner 上并行构建。macOS Apple Silicon 提供 ZIP，Windows x64 提供 EXE，Linux x64 提供 AppImage。生产集群只提供下载门户，浏览器直接向 GitHub 获取安装包。

构建使用部署仓当前提交在 `apps/desktop` 固定的 [开源桌面端仓库](https://github.com/trpg-chat/trpg-chat-desktop-client) 提交。`dev` 仅运行 `artifact` 模式，以临时密钥验证三平台的签名打包，并将构建产物和校验文件保存 7 天。正式发布从 `main` 运行。`private-release` 模式将三个安装包发布到私有部署仓的 `desktop-v<版本>` Release，供有访问权限的账号验证。该模式使用具有 `contents: write` 权限的工作流 GitHub Token。

面向访客公开下载使用 `public-release`，资产发布到 `trpg-chat/trpg-chat-desktop-client` 的 Releases。在部署仓的 `desktop-release` Environment 配置 `DESKTOP_OPEN_RELEASE_TOKEN`，赋予它开源桌面端仓库的 `Contents: write` 权限。继续使用现有的 `TAURI_SIGNING_PRIVATE_KEY` 和 `TAURI_SIGNING_PRIVATE_KEY_PASSWORD` 签署更新包。公开 Release 需包含三个平台的安装包、更新资产和 `latest.json`。发布新版本前先更新桌面端的项目版本。当前 macOS 构建使用临时签名，尚未经过 Apple 公证。

首次迁移按以下顺序执行。

1. 合并已获授权的桌面端和部署仓发布 PR，确认部署仓 `main` 已固定本次公开版本的桌面端提交。从 `main` 手动运行 `desktop-release.yml` 的 `public-release` 模式，确认开源仓的签名 Release 已公开，三个安装包、更新资产和 `latest.json` 均可匿名获取。
2. 清除发布机上仍指向旧仓的 `DESKTOP_RELEASE_BASE_URL` 或 `DESKTOP_DOWNLOAD_URL` 覆盖项。重新部署网页，并验证 `/download/` 的三个链接均从开源仓下载。后续版本沿用相同资产名，门户会指向最新版本。
3. 从部署仓 `main` 手动运行 `desktop-updater-bridge.yml`，明确指定已验证的开源版本。此工作流使用既有的 `DESKTOP_RELEASE_TOKEN` 和其在 `trpg-chat/trpg-chat-downloads` 的 `Contents: write` 权限，在旧下载仓创建桥接 Release。历史 Release 继续保留，桥接 Release 提供三个安装包和指向开源仓已签名更新资产的 `latest.json`。使用仍配置旧更新地址的公开客户端验证升级，再确认升级后的客户端通过开源仓检查更新。
4. 在三个平台确认升级后的应用设置、已有登录会话和新装下载均可用，再归档私有桌面端源码仓。保留旧下载仓的桥接 Release，供稍后升级的客户端使用。

## 单副本测试站

聊天端为 [测试聊天站](https://test.trpg-chat.guyuemochen.tech/)，运营后台为 [测试后台](https://dashboard.test.trpg-chat.guyuemochen.tech/)。`trpg-chat-test` 命名空间中，聊天端、后台、API、PostgreSQL、Redis 和 Mailpit 各运行一个副本。实时服务按分片部署，各分片初始运行一个副本。测试账号、消息和登录会话存入测试专用的 2 GiB 本地 PVC。Redis 在线状态和 Mailpit 邮件会随 Pod 重建清空。可在有集群权限的机器上运行 `kubectl -n trpg-chat-test port-forward deployment/mailpit 8025:8025`，再打开本机 8025 端口检查密码重置邮件。

首次部署时，在有集群管理权限的 Linux 主机运行 `bash deploy/k3s/bootstrap-test.sh`。脚本创建命名空间与专用数据库、Redis、管理员凭据，并复制只读 GHCR 拉取凭据。测试管理员邮箱为 `admin@trpg-test.invalid`，初始密码从该命名空间的 `trpg-chat-config` Secret 的 `ADMIN_PASSWORD` 键获取。

聊天端的 **Deploy test chat** 工作流在推送 `dev` 后构建该次提交，并用镜像摘要滚动更新 `trpg-chat-test` 中的 `chat` Deployment。公网的 `/build-revision.txt` 可查到当前聊天端提交。首次配置或更换密钥时，生成专用 SSH 密钥，在 test 集群的 SSH 主机上以管理员身份运行 `bash deploy/k3s/install-test-chat-rollout.sh <公钥文件>`。它为受限 SSH 账号配置只可更新该 Deployment 的 Kubernetes 权限。在聊天仓 `test-chat` Environment 中只允许 `dev` 部署，配置 `K3S_HOST`、`K3S_PORT` 变量和 `K3S_SSH_KEY`、`K3S_KNOWN_HOSTS` Secret。测试命名空间的 `ghcr-pull` 还需能读取 `trpg-chat/trpg-chat-web-test` 镜像。

在已配置 Git 和 GHCR 凭据的构建机执行 `bash deploy/local-release.sh test trpg-chat-test.yaml`。脚本从部署仓和五个服务的 dev 构建，记录组件提交并生成固定镜像摘要的清单。在能访问测试集群的机器运行：

```sh
bash deploy/k3s/apply-test.sh trpg-chat-test.yaml
```

构件中的应用镜像按摘要固定。脚本等待数据服务及 API 就绪后，再更新实时服务和两个前端。首次部署时，将 `configure-edge.sh` 和 `edge-nginx.conf` 放在 worker 的同一目录，以 root 运行 `bash configure-edge.sh --test`，为两个测试域名配置 HTTPS。首次启用登录 IP 记录或聊天端、后台 Service 重建并更换 ClusterIP 后，重新执行该命令。


### 测试环境的实时分片

服主在「服务器设置 → 实时分片」更改频道推送所在的分片。默认分片优先调度至 `kvm-worker`，分片 2 优先调度至 `kvm-main`。这两个首选节点使用软亲和性。实时服务收到分片变更后会关闭该跑团的频道连接，客户端重连到新分片并补拉历史。登录、消息写入、历史查询和账号级未读通知使用共享服务。测试环境的两个分片使用同一镜像摘要。

在测试覆盖层声明新的 `realtime-<分片 ID>` Deployment 和同名 Service，设置该 Deployment 的 `REALTIME_POOL` 和首选节点，并将分片 ID 加入后端的 `REALTIME_POOLS`。需要扩容时，在该覆盖层调整目标 Deployment 的副本数。新增副本会通过 Redis 定期报告所在节点、活跃连接数和 `REALTIME_CONNECTION_TARGET`。测试的初始目标是每副本 200 条 SSE 连接。按压测结果调整目标，Dashboard 会显示每个分片的合计估算余量。这个目标用于容量规划。

默认分片在测试及生产都保留原有 Service 名称。分片 Service 暂无可用端点时，入口会回退到默认实时服务。正式站启用同一组分片，新建服务器从默认分片开始。

### 测试环境的通知中心

私有通知服务使用独立的 Deployment 和镜像。测试构建从 notifications 仓库的 `dev` 取源码，后端先执行数据库迁移，再上线通知服务和聊天前端。聊天站点通过同源 `/api/notifications` 读取收件箱。账号 SSE 提醒客户端刷新，客户端回到前台和定时刷新时也会补读。

通知中心支持全服公告和跑团邀请。Dashboard 继续在「全服通知」发布或撤回公告，跑团管理继续处理邀请。通知服务保存个人已读状态。生产构建使用发布脚本中固定的通知服务提交，连接正式站的 PostgreSQL schema。
