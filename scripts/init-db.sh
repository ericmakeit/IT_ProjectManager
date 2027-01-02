#!/usr/bin/env bash
# ============================================================================
# 空外部 PostgreSQL 库一次性初始化：Flyway 基线迁移 -> 基线验收 -> 授权 -> 安全验收
# 从项目根目录执行：bash scripts/init-db.sh [--start]
#   * 无参：使用预置镜像，仅完成迁移与授权验收，不启动常驻服务；
#   * --start：先由源码构建 frontend / backend / backup 镜像，迁移与授权验收通过后再启动全部服务。
#
# 约束：
#   * 仅借用 deploy/docker-compose.yml 的 backend / backup 镜像（run --rm --no-deps），
#     不创建常驻额外容器；未传 --start 时不启动 compose 常驻服务；
#   * 平台迁移账号、只读账号、备份账号口令仅从当前 shell 环境读取，
#     不 source .env、不打印任何凭据、不把口令写入命令行参数；
#   * 迁移使用同一 itpm.jar + SPRING_PROFILES_ACTIVE=migrate，自动迁移后退出；
#   * 验收/授权 SQL 通过只读挂载 /sql 由 backup 镜像的 psql 16 客户端执行，
#     六个应用/只读/备份凭据以环境变量传入 psql 进程供 \getenv 使用。
# ============================================================================
set -euo pipefail

if [ "$#" -gt 1 ]; then
  echo "仅支持一个可选参数 --start。" >&2
  echo "用法：bash scripts/init-db.sh [--start]" >&2
  exit 1
fi
case "${1:-}" in
  "") START_SERVICES=0 ;;
  --start) START_SERVICES=1 ;;
  *)
    echo "未知参数：$1（仅支持 --start）。" >&2
    echo "用法：bash scripts/init-db.sh [--start]" >&2
    exit 1
    ;;
esac

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMPOSE_FILE="$REPO_ROOT/deploy/docker-compose.yml"
SQL_DIR="$REPO_ROOT/db"

# Git Bash / MSYS 下将挂载源路径转为 Docker 可识别的盘符形式
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    export MSYS_NO_PATHCONV=1
    if command -v cygpath >/dev/null 2>&1; then
      COMPOSE_FILE="$(cygpath -m "$COMPOSE_FILE")"
      SQL_DIR="$(cygpath -m "$SQL_DIR")"
    fi
    ;;
esac

required_vars=(
  DB_HOST DB_NAME
  MIGRATION_DB_USER MIGRATION_DB_PASSWORD
  DB_USER DB_PASSWORD
  RO_DB_USER RO_DB_PASSWORD
  BACKUP_DB_USER BACKUP_DB_PASSWORD
  REDIS_PASSWORD JWT_SECRET
)

missing=()
for name in "${required_vars[@]}"; do
  if [ -z "${!name:-}" ]; then
    missing+=("$name")
  fi
done
if [ "${#missing[@]}" -gt 0 ]; then
  echo "缺少必需的环境变量（仅从当前 shell 环境读取，不自动 source .env）：" >&2
  printf '  - %s\n' "${missing[@]}" >&2
  echo "用法见脚本头部注释或 deploy/README.md。" >&2
  exit 1
fi

if [ "$(LC_ALL=C printf '%s' "$JWT_SECRET" | wc -c)" -lt 32 ]; then
  echo "JWT_SECRET 长度不足 32 字节（仅校验长度，不打印密钥）。" >&2
  exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
  echo "需要 Docker Compose v2（docker compose 子命令）。" >&2
  exit 1
fi

for sql in "$SQL_DIR/verify-baseline.sql" "$SQL_DIR/security/provision.sql" "$SQL_DIR/security/verify.sql"; do
  if [ ! -f "$sql" ]; then
    echo "缺少 SQL 文件：${sql#$REPO_ROOT/}" >&2
    exit 1
  fi
done
if [ ! -f "$REPO_ROOT/backend/src/main/resources/db/migration/V1__baseline.sql" ]; then
  echo "缺少 Flyway 基线 V1__baseline.sql" >&2
  exit 1
fi

total_steps=2
step=0
if [ "$START_SERVICES" -eq 1 ]; then
  total_steps=4
  echo "[1/4] 从源码构建 frontend / backend / backup 镜像（redis 使用公开镜像）"
  docker compose -f "$COMPOSE_FILE" build frontend backend backup
  step=1
fi

echo "[$((step + 1))/$total_steps] 执行 Flyway 基线迁移（backend 镜像，profile=migrate，一次性容器）"
# DB_USER / DB_PASSWORD 仅在本条命令子进程内覆盖为迁移凭据；
# -e VAR 从当前 shell 读取值，不把口令放入命令行；清空常驻业务凭据避免带入迁移容器。
DB_USER="$MIGRATION_DB_USER" DB_PASSWORD="$MIGRATION_DB_PASSWORD" \
docker compose -f "$COMPOSE_FILE" run --rm --no-deps \
  -e SPRING_PROFILES_ACTIVE=migrate \
  -e DB_USER -e DB_PASSWORD \
  -e REDIS_HOST= -e REDIS_PORT= -e REDIS_PASSWORD= \
  -e JWT_SECRET= \
  -e FILE_STORAGE_PATH= -e BACKUP_AGENT_URL= -e BACKUP_DIR= \
  -e BACKUP_KEEP_DAYS= \
  backend

echo "[$((step + 2))/$total_steps] 执行基线验收、账号授权与安全验收（backup 镜像 psql 16，只读挂载 /sql）"
# 平台账号口令仅以 PGPASSWORD 供 psql 连接认证，不作为 \getenv 变量注入 SQL；
# 仅注入 DB_USER/DB_PASSWORD/RO_*/BACKUP_* 六个凭据供 SQL 的 \getenv 使用；
# 仅作用于本次 --rm 一次性容器，不影响任何常驻服务。
PGPASSWORD="$MIGRATION_DB_PASSWORD" \
docker compose -f "$COMPOSE_FILE" run --rm --no-deps \
  -v "$SQL_DIR:/sql:ro" \
  -e PGPASSWORD \
  -e DB_USER -e DB_PASSWORD \
  -e RO_DB_USER -e RO_DB_PASSWORD \
  -e BACKUP_DB_USER -e BACKUP_DB_PASSWORD \
  --entrypoint psql \
  backup \
    -X -v ON_ERROR_STOP=1 \
    -h "$DB_HOST" -p "${DB_PORT:-5432}" \
    -U "$MIGRATION_DB_USER" -d "$DB_NAME" \
    -f /sql/verify-baseline.sql \
    -f /sql/security/provision.sql \
    -f /sql/security/verify.sql

if [ "$START_SERVICES" -eq 1 ]; then
  echo "[4/4] 启动常驻服务并等待健康检查"
  docker compose -f "$COMPOSE_FILE" up -d --no-build --wait --wait-timeout 200
fi

echo "初始化完成：基线迁移、验收与最小权限授权均已通过。"
