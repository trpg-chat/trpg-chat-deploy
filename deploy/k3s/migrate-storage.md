# 切换到现有 PostgreSQL 和 Redis

目标是 `postgresql-rw.postgresql-ha.svc.cluster.local` 的现有数据库 `app`、schema `trpg_chat`，以及由 `redis-ha` 的三个 Sentinel 管理的 Redis。Redis 使用现有实例的 DB 15。上线前确认 DB 15 仍归本应用使用。

## 上线前准备

1. 用集群管理员身份应用 `deploy/k3s/rbac.yaml`，使部署账号可以检查 `trpg-chat-storage` 是否就绪。
2. 在现有 PostgreSQL 主库的 `app` 数据库中创建非超级用户登录角色 `trpg_chat`，为其设置独立密码，授予连接 `app` 的权限，并创建由该角色拥有的空 schema `trpg_chat`。应用使用该角色运行 Flyway。
3. 准备 `trpg-chat` 命名空间的 Secret `trpg-chat-storage`。其中 `DATABASE_PASSWORD` 为 `trpg_chat` 角色的密码，`REDIS_PASSWORD` 和 `REDIS_SENTINEL_PASSWORD` 分别取自 `redis-ha/redis-ha-auth` 的 `redis-password` 和 `sentinel-password`。键 `ca.crt` 放入用于验证 PostgreSQL 主服务证书的证书。当前集群使用自签名证书，可复制 `postgresql-ha/postgresql-tls` 的公有 `tls.crt`。证书更换时同步更新这个键。已有生产数据时，在导入完成后再创建 Secret。

将三个密码分别写入仓库外受限目录中的独立文件，密码文件末尾不加换行。将 PostgreSQL 证书以 PEM 格式放在同一目录：

```sh
kubectl -n trpg-chat create secret generic trpg-chat-storage \
  --from-file=DATABASE_PASSWORD=/private/path/database-password \
  --from-file=REDIS_PASSWORD=/private/path/redis-password \
  --from-file=REDIS_SENTINEL_PASSWORD=/private/path/sentinel-password \
  --from-file=ca.crt=/private/path/postgres-ca.crt
```

## 迁移旧生产数据

先获得本次发布授权，再暂停旧后端写入。从仓库根目录执行以下命令，等旧后端的 Pod 全部退出后保留原始备份：

```sh
umask 077
kubectl -n trpg-chat scale deployment/backend --replicas=0
kubectl -n trpg-chat wait --for=delete pod -l app=backend --timeout=120s
kubectl -n trpg-chat exec deployment/postgres -- sh -ec '
  export PGPASSWORD="$POSTGRES_PASSWORD"
  exec pg_dump -h 127.0.0.1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    --schema=public --no-owner --no-privileges --no-comments
' > /private/path/trpg-legacy.sql
python3 deploy/k3s/remap-legacy-dump.py < /private/path/trpg-legacy.sql > /private/path/trpg-shared.sql
```

使用当前 PostgreSQL 主库的管理连接执行事务化导入，将表、约束、序列位置和 Flyway 历史一并恢复。在下例中，管理员先连接现有 `app` 数据库，再切换到 `trpg_chat` 角色，使该角色拥有导入对象：

```sh
psql --dbname=app --single-transaction --set=ON_ERROR_STOP=1 \
  --command='SET ROLE trpg_chat' --file=/private/path/trpg-shared.sql
```

核对新旧表的行数，包括 `users`、`servers`、`messages` 和 `flyway_schema_history`。Redis 的旧限流计数和在线状态会自然过期，切换后由现有 Redis 集群重新维护。

创建 `trpg-chat-storage` 后，合并发布 PR，让 GitHub Actions 发布新后端。验证后台管理员登录、聊天数据及 Redis 健康检查。验证成功后可停止旧 `postgres`、`redis` 工作负载，并移除旧 Service 和 NetworkPolicy。先保留旧 PVC 和备份。若切换失败且新库尚无业务写入，可回滚后端工作负载连接旧库。新库已接收写入时，回滚前须先迁回新增数据。
