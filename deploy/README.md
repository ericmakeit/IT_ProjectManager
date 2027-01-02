# 阶段 0 部署与初始化说明

编排只包含 `frontend`、`backend`、`redis` 和 `backup` 四个服务。PostgreSQL 独立部署。真实内网地址、账号名与口令一律不入库。多环境并行运行时请分别使用独立工作目录、Compose 项目名、数据库、角色和宿主端口，避免共用相对路径下的数据卷。

## 文件清单

| 文件 | 用途 |
|---|---|
| `docker-compose.yml` | 4 服务编排，显式凭据白名单、健康检查、日志轮转、只读挂载 |
| `.env.example` | 通用占位样板，复制到 `deploy/.env` 后填真实值 |
| `backend.Dockerfile` | `maven:3.9-eclipse-temurin-17` 构建 `itpm.jar` 并校验含 `V1__baseline.sql` → `eclipse-temurin:17-jre`（基础镜像已内置 `curl`） |
| `frontend.Dockerfile` | `node:22.11.0-alpine` 执行 `npm ci` / `npm run build` → `nginx:1.27-alpine` |
| `nginx.conf` | SPA history 回退、`/api` 转发到 `backend:8080`、静态资源缓存 |
| `backup.Dockerfile` | `postgres:16-alpine` + 独立轻量内部 agent |
| `backup-agent.py` | 阶段 0 仅提供 `/healthz`、`/readyz` 与显式拒绝导出 |
| `.gitignore` | 忽略 `.env`、`data/` 与备份文件 |

## 一、准备与启动顺序

### 准备外部数据库和配置

在项目根目录执行以下操作。要求 Docker Compose v2、Bash 和能从容器访问的独立 PostgreSQL 空库，建议使用 PostgreSQL 16 和 UTF-8。请先核对目标库，授权脚本会收紧该库的公共权限。迁移账号需能创建角色、授权 `pg_read_all_data` 和管理目标库对象。三个业务账号须使用不同的新名称和独立口令。

```bash
test -e deploy/.env || cp deploy/.env.example deploy/.env
chmod 600 deploy/.env
```

编辑 `deploy/.env`，替换样板中的全部占位值，设置真实的数据库连接、应用和备份账号、Redis 单行口令以及至少 32 个随机字节生成的 JWT 密钥。本机测试可设 `REGISTRY=local`、`FRONTEND_HTTP_PORT=127.0.0.1:18080`。外部数据库地址必须可从容器解析，容器内的 `localhost` 指向容器本身。

### 首次从源码启动

初始化脚本只从进程环境读取变量。可由运维密钥管理工具注入，也可在部署主机上按下方方式准备临时 Bash 会话。仅加载本人编写并检查过的配置，要求兼容 Bash 的 `KEY='value'` 语法，不能包含命令。不要开启命令跟踪。迁移和只读账号在终端临时输入，勿写入运行配置。

```bash
(
  set -e
  set -a
  . ./deploy/.env
  set +a
  read -r -p '迁移账号 ' MIGRATION_DB_USER
  read -r -s -p '迁移口令 ' MIGRATION_DB_PASSWORD
  echo
  read -r -p '只读账号 ' RO_DB_USER
  read -r -s -p '只读口令 ' RO_DB_PASSWORD
  echo
  export MIGRATION_DB_USER MIGRATION_DB_PASSWORD RO_DB_USER RO_DB_PASSWORD
  bash scripts/init-db.sh --start
)
```

若所需变量均已由运维工具导出，可直接运行 `bash scripts/init-db.sh --start`。脚本先构建 frontend、backend、backup 三个镜像，随后完成 Flyway V1、表与种子核验、三账号授权与安全验收，最后启动四个服务并等待就绪。首次构建需要访问公开基础镜像和依赖源。

### 已有镜像或已初始化环境

离线安装时，先导入与配置相符的三个应用镜像及 `redis:7.2-alpine`。若库尚未初始化，在上面的临时会话中去掉 `--start`，执行 `bash scripts/init-db.sh`。该模式使用已有的 backend、backup 镜像，只做初始化。

初始化完成后，只需常驻配置即可启动和检查状态。

```bash
docker compose -f deploy/docker-compose.yml up -d --wait
docker compose -f deploy/docker-compose.yml ps
```

通过前端端口打开 `/login`，直接刷新应能加载登录页。`/actuator/health` 应返回 `{"status":"UP"}`。未登录访问 `/api/v1/` 下的受保护接口应返回 401。阶段 0 无可登录的默认账号。

宿主访问端口由 `FRONTEND_HTTP_PORT` 控制（默认 8080 → 容器 80）。`backend` 容器内 8080、`redis` 6379、`backup` 8090 均只暴露在 `itpm` 内部网络，不映射宿主端口。`backend` 仅等待 `redis` 健康，**不依赖 `backup` 健康**，备份故障不会牵连业务后端启动。

## 二、凭据隔离（白名单）

Compose 自动读取 `deploy/.env` 做变量插值，但**未使用 `env_file`**，每个服务仅接收白名单变量：

| 服务 | 可访问凭据 |
|---|---|
| `frontend` | 无数据库/缓存凭据（仅 `TZ`） |
| `backend` | `DB_USER` / `DB_PASSWORD`、`REDIS_PASSWORD`、`JWT_SECRET`；备份卷只读挂载 `/app/backups`（`BACKUP_DIR`） |
| `redis` | `REDIS_PASSWORD` 与健康检查用的同值 `REDISCLI_AUTH`，通过标准输入配置 Redis 认证 |
| `backup` | `BACKUP_DB_USER` / `BACKUP_DB_PASSWORD`；备份卷可写 `/backup`（`BACKUP_AGENT_DIR`，与后端 `BACKUP_DIR` 分名，避免串用） |

迁移平台账号口令（`MIGRATION_DB_PASSWORD`）、只读账号口令（`RO_DB_PASSWORD`）不进入任何常驻服务。

## 三、初始化脚本细节

`scripts/init-db.sh` 仅借用 compose 的 `backend` / `backup` 镜像执行 `run --rm --no-deps`，不创建常驻额外容器：

1. `backend` 镜像一次性容器（`SPRING_PROFILES_ACTIVE=migrate`，`DB_USER` / `DB_PASSWORD` 覆盖为迁移凭据），由同一 `itpm.jar` 执行 Flyway 自动迁移后退出；迁移容器内清空业务运行凭据。
2. `backup` 镜像一次性 `psql` 16 容器，使用 `psql -X -v ON_ERROR_STOP=1`、只读挂载 `db/` 至 `/sql`，依次执行 `verify-baseline.sql`、`security/provision.sql`、`security/verify.sql`；平台口令仅经 `PGPASSWORD` 用于认证，六个应用/只读/备份凭据以环境变量传入 `psql` 进程供 `\getenv` 使用。

## 四、阶段 0 备份容器说明

内部 agent 监听 `8090`（仅 `itpm` 网络可达）：

- `GET /healthz`：返回 agent 状态与 `pg_dump --version`，确认客户端工具就绪。
- `GET /readyz`：以 `default_transaction_read_only=on` 验证备份账号具备 `pg_read_all_data` 只读全库权限；未就绪返回 503。
- `POST /internal/backups`：阶段 0 固定返回 501，**禁止明文归档或模拟导出**；加密归档导出在后续阶段实现。

compose 对 `backup` 的健康检查要求 `/healthz` 与 `/readyz` 同时通过。备份容器不写数据库，也不生成任何备份文件；后端只调度与记账（后续阶段接入）。

## 五、常用运维

```bash
cd deploy
docker compose ps
docker compose logs -f backend
docker compose logs -f backup
docker compose exec backup pg_dump --version
docker compose exec backup wget -qO- http://127.0.0.1:8090/readyz
docker compose down                # 停止但保留 ./data 卷
```

运行时卷位于 `deploy/data/`：`files`（附件，需单独备份）、`backups`（备份容器可写、后端只读）、`redis`（AOF 持久化）。三者均不入库。
