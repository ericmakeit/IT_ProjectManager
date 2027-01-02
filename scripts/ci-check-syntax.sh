#!/usr/bin/env bash
# 仅检查版本控制内的脚本语法、YAML 语法与 LF 行尾（不扫描未跟踪私有文件，不修改任何文件）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
PY="$(command -v python3 || command -v python || true)"

file_list="$(mktemp)"
trap 'rm -f -- "$file_list"' EXIT
git ls-files -z > "$file_list"
mapfile -d '' FILES < "$file_list"
[ "${#FILES[@]}" -gt 0 ] || { echo 'ERROR: 无可检查的 Git 文件' >&2; exit 1; }

sh_files=()
py_files=()
yaml_files=()
lf_files=()

for f in "${FILES[@]}"; do
  [ -f "$f" ] || continue
  case "$f" in
    *.sh) sh_files+=("$f"); lf_files+=("$f") ;;
    *.py) py_files+=("$f"); lf_files+=("$f") ;;
    *.yml|*.yaml) yaml_files+=("$f"); lf_files+=("$f") ;;
    *.sql|*.json|*.java|*.ts|*.vue|*.conf|*.Dockerfile|*/pom.xml|.gitignore|.gitattributes) lf_files+=("$f") ;;
  esac
done

echo "==> bash -n (${#sh_files[@]} 个 shell 脚本)"
for f in "${sh_files[@]}"; do
  bash -n "$f"
done

if [ "${#py_files[@]}" -gt 0 ] || [ "${#yaml_files[@]}" -gt 0 ] || [ "${#lf_files[@]}" -gt 0 ]; then
  [ -n "$PY" ] || { echo 'ERROR: 缺少 python3 或 python' >&2; exit 1; }
fi

echo "==> Python 语法 (${#py_files[@]} 个脚本)"
if [ "${#py_files[@]}" -gt 0 ]; then
  printf '%s\0' "${py_files[@]}" | "$PY" -c '
import ast, pathlib, sys
for name in sys.stdin.read().split("\0"):
    if name:
        ast.parse(pathlib.Path(name).read_text(encoding="utf-8"), filename=name)
'
fi

echo "==> YAML 语法 (${#yaml_files[@]} 个配置)"
if [ "${#yaml_files[@]}" -gt 0 ]; then
  printf '%s\0' "${yaml_files[@]}" | "$PY" -c '
import pathlib, sys
try:
    import yaml
except ImportError:
    sys.exit("ERROR: 缺少 PyYAML，请安装 PyYAML==6.0.2")
for name in sys.stdin.read().split("\0"):
    if name:
        list(yaml.safe_load_all(pathlib.Path(name).read_text(encoding="utf-8")))
'
fi

echo "==> LF 行尾强制检查 (${#lf_files[@]} 个脚本/配置/SQL)"
if [ "${#lf_files[@]}" -gt 0 ]; then
  printf '%s\0' "${lf_files[@]}" | "$PY" -c '
import pathlib, sys
bad = [name for name in sys.stdin.read().split("\0")
       if name and b"\r" in pathlib.Path(name).read_bytes()]
if bad:
    print("ERROR: 以下文件含 CR，必须为 LF：", ", ".join(bad), file=sys.stderr)
    sys.exit(1)
'
fi

echo "OK: 语法与 LF 检查通过"
