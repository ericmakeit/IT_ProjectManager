#!/usr/bin/env bash
# 阶段 0 共用 CI 检查入口：GitHub Actions 与 Gitee Go 均调用本脚本。
# 仅编译、测试与脚本语法 / SQL 语法 / 脱敏检查，不部署、不推送、不连内网。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOLS_DIR="${CI_TOOLS_DIR:-${TMPDIR:-/tmp}/zukee-itpm-ci-tools}"

log() { printf '==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
PY="$(command -v python3 || command -v python || true)"

ensure_temurin17() {
  local java_ver
  java_ver="$(java -version 2>&1 || true)"
  if printf '%s' "$java_ver" | grep -q 'version "17\.' && printf '%s' "$java_ver" | grep -qi 'Temurin'; then
    log "JDK 17 Temurin 已就绪：$(printf '%s' "$java_ver" | head -n 2 | tr '\n' ' ')"
    return 0
  fi

  command -v curl >/dev/null 2>&1 || die '缺少 curl，无法安装 Temurin 17'
  mkdir -p "$TOOLS_DIR"
  log '安装 JDK 17 Temurin（清华 Adoptium 镜像，失败回退 Adoptium API）'
  local index_url='https://mirrors.tuna.tsinghua.edu.cn/Adoptium/17/jdk/x64/linux/'
  local tarball url
  tarball="$(curl -fsSL --retry 2 --connect-timeout 20 "$index_url" \
    | grep -o 'OpenJDK17U-jdk_x64_linux_hotspot_[0-9][0-9._]*\.tar\.gz' | sort -V | tail -n 1 || true)"
  url="${index_url}${tarball}"
  if [ -z "$tarball" ] || ! curl -fsSL --retry 2 --connect-timeout 20 -o "$TOOLS_DIR/temurin17.tar.gz" "$url"; then
    curl -fsSL --retry 2 --connect-timeout 20 \
      -o "$TOOLS_DIR/temurin17.tar.gz" \
      'https://api.adoptium.net/v3/binary/latest/17/ga/linux/x64/jdk/hotspot/normal/eclipse'
  fi
  mkdir -p "$TOOLS_DIR/temurin17"
  tar -xzf "$TOOLS_DIR/temurin17.tar.gz" -C "$TOOLS_DIR/temurin17" --strip-components=1
  export JAVA_HOME="$TOOLS_DIR/temurin17"
  export PATH="$JAVA_HOME/bin:$PATH"

  java_ver="$(java -version 2>&1 || true)"
  if ! printf '%s' "$java_ver" | grep -q 'version "17\.' || ! printf '%s' "$java_ver" | grep -qi 'Temurin'; then
    die "JDK 未满足 17 Temurin 基线：$(printf '%s' "$java_ver" | head -n 1)"
  fi
  log "JDK 17 Temurin 安装完成：$(printf '%s' "$java_ver" | head -n 2 | tr '\n' ' ')"
}

ensure_node2211() {
  local node_ver npm_major
  node_ver="$(node -v 2>/dev/null || true)"
  npm_major="$(npm -v 2>/dev/null | cut -d. -f1 || true)"
  if [ "$node_ver" = 'v22.11.0' ] && [ "$npm_major" = '10' ]; then
    log "Node $(node -v) / npm $(npm -v) 已就绪"
    return 0
  fi

  command -v curl >/dev/null 2>&1 || die '缺少 curl，无法安装 Node 22.11.0'
  mkdir -p "$TOOLS_DIR"
  log '安装 Node 22.11.0（公开镜像）'
  local url='https://cdn.npmmirror.com/binaries/node/v22.11.0/node-v22.11.0-linux-x64.tar.gz'
  if ! curl -fsSL --retry 2 --connect-timeout 20 -o "$TOOLS_DIR/node22.tar.gz" "$url"; then
    url='https://nodejs.org/dist/v22.11.0/node-v22.11.0-linux-x64.tar.gz'
    curl -fsSL --retry 2 --connect-timeout 20 -o "$TOOLS_DIR/node22.tar.gz" "$url"
  fi
  mkdir -p "$TOOLS_DIR/node22"
  tar -xzf "$TOOLS_DIR/node22.tar.gz" -C "$TOOLS_DIR/node22" --strip-components=1
  export PATH="$TOOLS_DIR/node22/bin:$PATH"

  node_ver="$(node -v 2>/dev/null || true)"
  npm_major="$(npm -v 2>/dev/null | cut -d. -f1 || true)"
  if [ "$node_ver" != 'v22.11.0' ] || [ "$npm_major" != '10' ]; then
    die "Node/npm 未满足 22.11.0 / npm 10 基线：node=${node_ver} npm=${npm_major}"
  fi
  log "Node $(node -v) / npm $(npm -v) 安装完成"
}

run_backend() {
  ensure_temurin17
  [ -f "$ROOT/backend/pom.xml" ] || die '缺少 backend/pom.xml'
  log '后端：mvn -B verify'
  (cd "$ROOT/backend" && mvn -B verify)
}

run_frontend() {
  ensure_node2211
  [ -f "$ROOT/frontend/package.json" ] || die '缺少 frontend/package.json'
  [ -f "$ROOT/frontend/package-lock.json" ] || die '缺少 frontend/package-lock.json（npm ci 需要锁文件）'
  log '前端：npm ci'
  (cd "$ROOT/frontend" && npm ci)
  log '前端：npm run typecheck'
  (cd "$ROOT/frontend" && npm run typecheck)
  log '前端：npm test'
  (cd "$ROOT/frontend" && npm test)
  log '前端：npm run build'
  (cd "$ROOT/frontend" && npm run build)
}

run_sql() {
  [ -n "$PY" ] || die '缺少 python3 或 python，无法执行 SQL 语法检查'
  log 'pglast 离线解析迁移、授权与验收脚本'
  "$PY" "$ROOT/scripts/ci-check-sql.py"
}

run_security() {
  [ -n "$PY" ] || die '缺少 python3 或 python，无法执行脱敏检查'
  log '脱敏与公开依赖检查'
  "$PY" "$ROOT/scripts/ci-check-secrets.py"
}

run_syntax() {
  log 'Shell / Python / YAML 语法与 LF 检查'
  bash "$ROOT/scripts/ci-check-syntax.sh"
}

case "${1:-all}" in
  backend)  run_backend ;;
  frontend) run_frontend ;;
  sql)      run_sql ;;
  security) run_security ;;
  syntax)   run_syntax ;;
  gates)    run_syntax; run_sql; run_security ;;
  all)      run_backend; run_frontend; run_syntax; run_sql; run_security ;;
  *)
    printf '用法：%s {all|backend|frontend|gates|sql|security|syntax}\n' "$0" >&2
    exit 2
    ;;
esac
