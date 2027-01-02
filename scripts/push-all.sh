#!/usr/bin/env bash
# 双远端（gitee + github）安全推送脚本。
# 约束：
#   - 禁止任何 force 推送：两平台各自保留自己的根提交，force 会抹掉一侧历史；
#   - 校验两侧根提交 7e7db70 / 86eacbd 均可从 HEAD 到达；
#   - 远端名严格限定为 gitee / github，不接受外部 ref 或任意参数；
#   - 先完成预检（工作树、分支、根提交、远端、快进、脱敏与脚本语法），再推送。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

REMOTES=(gitee github)
EXPECTED_URLS=(
  "gitee|https://gitee.com/ericmakeit/IT_ProjectManager.git"
  "github|https://github.com/ericmakeit/IT_ProjectManager.git"
)
ROOTS=(7e7db70 86eacbd)
BRANCH_RE='^(master|develop|feature/[A-Za-z0-9._/-]+|release/[A-Za-z0-9._/-]+|hotfix/[A-Za-z0-9._/-]+|t3/[A-Za-z0-9._/-]+)$'
TAG_RE='^v[0-9]+\.[0-9]+\.[0-9]+([-+][A-Za-z0-9._-]+)?$'

log() { printf '==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
PY="$(command -v python3 || command -v python || true)"

PREFLIGHT_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --preflight|--check) PREFLIGHT_ONLY=1 ;;
    --force|-f|--force-with-lease) die '禁止 force 推送（两平台根提交不同，会丢失一侧历史）' ;;
    *) die "拒绝外部 ref 或任意参数：$arg（仅允许 --preflight/--check）" ;;
  esac
done

log '预检 1/7：仓库与环境'
command -v git >/dev/null 2>&1 || die '缺少 git'
# Git Bash 的 pwd 与 git rev-parse --show-toplevel 路径格式可能不同，统一用 git 输出比较
[ "$(git rev-parse --show-toplevel)" = "$(git -C "$ROOT" rev-parse --show-toplevel)" ] \
  || die '请在仓库根目录执行本脚本'
[ -z "$(git status --porcelain --untracked-files=all)" ] || die '工作树不干净，先提交或清理，避免推送私密本地数据'

log '预检 2/7：当前分支'
BRANCH="$(git symbolic-ref --quiet --short HEAD)" || die 'HEAD 处于分离状态，拒绝推送任意 ref'
[[ "$BRANCH" =~ $BRANCH_RE ]] || die "分支名不符合策略：$BRANCH"

log '预检 3/7：双根可达性'
for root in "${ROOTS[@]}"; do
  git cat-file -e "${root}^{commit}" 2>/dev/null || die "本地历史缺少根提交 $root，请先按首次接入流程合并"
  git merge-base --is-ancestor "$root" HEAD || die "根提交 $root 不可从 HEAD 到达，拒绝推送"
done

log '预检 4/7：远端名与地址'
actual_remotes="$(git remote | sort | tr '\n' ' ')"
[ "$actual_remotes" = 'gitee github ' ] || die "远端名必须严格为 gitee/github，实际：$actual_remotes"
for entry in "${EXPECTED_URLS[@]}"; do
  name="${entry%%|*}"
  url="${entry#*|}"
  # 同时校验读取地址与所有推送地址。错误信息不回显可能带凭据的 URL。
  [ "$(git remote get-url --all "$name")" = "$url" ] || die "远端 $name 读取地址不匹配"
  [ "$(git remote get-url --all --push "$name")" = "$url" ] || die "远端 $name 推送地址不匹配"
done

log '预检 5/7：远端快进检查（只读 fetch）'
for remote in "${REMOTES[@]}"; do
  git fetch --no-tags "$remote"
done
for remote in "${REMOTES[@]}"; do
  if git rev-parse --verify --quiet "refs/remotes/${remote}/${BRANCH}" >/dev/null; then
    git merge-base --is-ancestor "refs/remotes/${remote}/${BRANCH}" HEAD \
      || die "${remote}/${BRANCH} 领先本地 HEAD，需先合并（本脚本禁止 force）"
  fi
done

log '预检 6/7：脚本语法与 LF'
bash scripts/ci-check-syntax.sh

log '预检 7/7：脱敏与私密数据检查'
[ -n "$PY" ] || die '缺少 python3 或 python，无法执行脱敏检查'
"$PY" scripts/ci-check-secrets.py
if "$PY" -c 'import pglast' >/dev/null 2>&1; then
  "$PY" scripts/ci-check-sql.py
else
  printf '提示：未安装 pglast，跳过 SQL 语法预检（CI 中会执行）\n' >&2
fi

if [ "$PREFLIGHT_ONLY" -eq 1 ]; then
  echo '预检通过（未执行推送）'
  exit 0
fi

log "推送分支 $BRANCH 到 gitee + github（禁止 force）"
for remote in "${REMOTES[@]}"; do
  git push "$remote" "refs/heads/${BRANCH}:refs/heads/${BRANCH}"
done

# 只推送从 HEAD 可达且符合语义化版本命名的标签，避免带出本地私有标签
tags=()
while IFS= read -r tag; do
  [[ "$tag" =~ $TAG_RE ]] && tags+=("$tag")
done < <(git tag --merged HEAD)

if [ "${#tags[@]}" -gt 0 ]; then
  log "推送 ${#tags[@]} 个可达版本标签到 gitee + github"
  for remote in "${REMOTES[@]}"; do
    for tag in "${tags[@]}"; do
      git push "$remote" "refs/tags/${tag}:refs/tags/${tag}"
    done
  done
fi

echo "已同步 $BRANCH 与版本标签到 gitee + github"
