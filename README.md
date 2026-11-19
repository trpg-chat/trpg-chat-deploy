# TRPG Chat

面向跑团团体的聊天室。每个服务器有独立的成员、频道和权限。频道可以放在服务器根目录或归到一层分类下。新服务器会自动创建「大厅」频道。

## 本地运行

需要 Docker 和 Docker Compose。从 GitHub 获取源码时，使用有权访问项目私有仓库的账号克隆部署仓及其子模块。

```sh
git clone --recurse-submodules https://github.com/trpg-chat/trpg-chat-deploy.git
cd trpg-chat-deploy
```

如果已经克隆了部署仓，可以在仓库根目录运行 `git submodule update --init --recursive` 获取子模块。

```sh
cp .env.example .env
```

在 `.env` 中填写 `ADMIN_EMAIL` 和 `ADMIN_PASSWORD`，并更改 `DATABASE_PASSWORD`。平台管理员密码至少 10 个字符，最多 72 字节。空置管理员配置时，仍可使用聊天端注册普通账号。启动时仅创建指定的新管理员账号，已有管理员的密码更新通过密码重置完成。

```sh
docker compose up --build -d --wait
docker compose ps
```

| 入口 | 默认地址 |
| --- | --- |
| 聊天端 | http://localhost:4173 |
| 运营后台 | http://localhost:4174 |
| Mailpit 本地测试邮箱 | http://localhost:8025 |

PostgreSQL 和 Redis 使用 Docker 命名卷。日常停止服务使用 `docker compose down`。`docker compose down -v` 会删除数据库和 Redis 卷。

聊天端与运营后台通过各自的 Nginx 代理访问 Java 后端。在同一浏览器中，两个 localhost 端口共享登录 Cookie。测试双账号时分别使用不同的浏览器配置文件，或将其中一个放在隐私窗口。

## 手机访问

手机浏览器使用单栏聊天。顶部菜单打开服务器与频道抽屉，成员列表从右侧打开。输入法里的回车用于换行，点输入框旁的按钮发送消息。

如果要用同一局域网里的手机访问本机，在 `.env` 写入电脑的局域网 IP，例如：

```dotenv
CHAT_BIND_ADDRESS=192.168.1.20
PUBLIC_URL=http://192.168.1.20:4173
```

执行 `docker compose up -d`，然后用手机浏览器打开该地址。电脑端也可使用同一地址生成手机能打开的邀请链接。运营后台、PostgreSQL 和 Redis 绑定到本机回环地址。

## 桌面端

Tauri 桌面端位于 `apps/desktop`，连接当前部署的聊天网页并使用同一套账户与消息。下载门户位于聊天站点的 `/download/`，支持 Apple Silicon macOS、Windows x64 和 Linux x64 构建。也可以查看[桌面端源码与构建说明](https://github.com/trpg-chat/trpg-chat-desktop)。

## k3s 部署

GitHub Actions 在 `dev` 经 Pull Request 合入 `main` 后部署到 k3s。聊天端使用 `trpg-chat.guyuemochen.tech`，运营后台使用 `dashboard.trpg-chat.guyuemochen.tech`。集群初始化、域名入口与 Actions 配置见 [k3s 部署说明](deploy/k3s/README.md)。

## 开发

部署仓和各子模块仓都在 `dev` 开发和验证。按项目版本汇总变更并提交 `dev` 到 `main` 的发布 Pull Request，获得明确批准后再合并。组件合并后，在部署仓的 `dev` 更新对应子模块引用，再通过该版本的部署 Pull Request 发布。

开发需要 JDK 21、Maven 和 Node.js 22.12 或更新的 22.x 版本。先用 Docker 启动依赖，再在三个终端分别运行后端、聊天端和运营后台。

```sh
docker compose up -d --wait postgres redis
```

```sh
cd backend
mvn spring-boot:run
```

```sh
cd apps/chat
npm ci
npm run dev
```

```sh
cd apps/admin
npm ci
npm run dev
```

聊天端开发地址是 http://localhost:5173，后台开发地址是 http://localhost:5174。两个开发服务器把 API 代理到 8080。原生运行后端时，通过进程环境变量设置 `ADMIN_EMAIL`、`ADMIN_PASSWORD` 及与 Compose 一致的 `DATABASE_PASSWORD`。数据库和 Redis 默认监听宿主机的 55432 和 6379，可用 `DATABASE_URL` 和 `REDIS_PORT` 覆盖。两个前端之间的入口链接可用 `VITE_ADMIN_URL` 和 `VITE_CHAT_URL` 配置。

在宿主机开发时，如需测试密码重置，可运行 `docker compose up -d mailpit`，然后为后端设置 `SPRING_MAIL_HOST=127.0.0.1`、`SPRING_MAIL_PORT=1025` 和 `PUBLIC_URL=http://localhost:5173`。

## 实现结构

- `apps/chat` 是 React + TypeScript 聊天端。包括服务器、分类与频道、邀请、成员、资料、实时聊天和消息举报。
- `apps/admin` 是独立的 React + TypeScript 运营后台。包含用户与服务器状态管理、举报及上下文、审核决定和操作日志。
- `backend` 提供两个 Spring Boot 运行模式。`api` 处理 HTTP API 和 PostgreSQL 写入，`realtime` 处理 WebSocket 连接。Redis Pub/Sub 将已提交的消息变化广播给所有实时副本。
- 后端区分平台管理员与服务器内的服主、管理员和普通成员。首版私密频道对本服服主和管理员开放。频道删除后从聊天端归档，以便运营后台处理关联举报。
- 聊天端的 REST 和 WebSocket 客户端集中在 `apps/chat/src/api.ts`。Tauri 桌面端使用聊天站点的同源接口，登录会话由 WebView 的 Cookie 管理。
- Compose 默认将应用端口绑定到本机。通过 HTTPS 反向代理访问时，为对应前端设置 `CHAT_UPSTREAM_SCHEME=https` 或 `ADMIN_UPSTREAM_SCHEME=https`，并配置 `COOKIE_SECURE=true`、真实 SMTP 和对外的 `PUBLIC_URL`。使用 `docker compose up --build -d --wait --scale realtime=2` 可在本地运行两个实时副本。直接启动 Spring Boot 时，默认同时提供 HTTP API 和 WebSocket，方便使用 Vite 联调。
