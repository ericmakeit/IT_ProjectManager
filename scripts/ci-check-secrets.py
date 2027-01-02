#!/usr/bin/env python3
"""公开仓库脱敏与公开依赖检查（阶段 0 CI 门禁）。

设计原则（控制误报）：
- 只检查纳入版本控制的文件，不扫描本地未跟踪的 .env / 备份 / output 等私密文件；
- 样板与源码同样检查，仅豁免明确的占位值；
- 仅在行内包含 ci-allow 时允许显式豁免；
- 密钥/口令匹配要求键名上下文，避免把 SHA-256、Base64、普通测试字符串误判为密钥；
- 依赖只检查公开来源，不允许内网地址、git@/ssh 私服或 GPL-2.0 依赖进入产品清单。
不连接数据库、不读取任何令牌或环境变量凭据。
"""
from __future__ import annotations

import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

# 仅拦截仓库根级的数据/备份目录和明确的私有路径；
# deploy/backup（备份容器源码）与 Java 包路径中的 backup 不作为误报。
TOP_FORBIDDEN_DIRS = {"output", "backups", "backup", "data"}
FORBIDDEN_PREFIXES = ("deploy/offline/", "docs/private/", "db/backup/")
NESTED_FORBIDDEN_DIRS = {".workbuddy", ".venv", "venv", "target", "node_modules", "dist"}
FORBIDDEN_EXACT = {".env", ".git-credentials", ".npmrc.private"}
FORBIDDEN_SUFFIX = (
    ".pem", ".key", ".p12", ".pfx", ".jks", ".keystore", ".dump", ".sql.gz",
    ".bak", ".sqlite", ".db",
)
FORBIDDEN_NAME_RE = re.compile(
    r"(?:^id_rsa|^id_ed25519|.*\.bak-.*|.*-内网.*|.*\.private\.md$|.*\.confidential\.md$)",
    re.IGNORECASE,
)
TEXT_SUFFIX = (
    ".md", ".sql", ".yml", ".yaml", ".sh", ".py", ".java", ".ts", ".vue",
    ".json", ".xml", ".conf", ".example", ".Dockerfile", ".css", ".scss", ".html",
)
TEXT_EXACT = {"Dockerfile", ".dockerignore", ".npmrc", ".gitignore", ".gitattributes", ".env.example"}

PRIVATE_IP = re.compile(
    r"(?<![\d.])(?:192\.168\.\d{1,3}\.\d{1,3}"
    r"|10\.\d{1,3}\.\d{1,3}\.\d{1,3}"
    r"|172\.(?:1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3})(?![\d.])"
)
PEM_KEY = re.compile(r"-----BEGIN (?:RSA |EC |DSA |OPENSSH |ENCRYPTED )?PRIVATE KEY-----")
SECRET_ASSIGN = re.compile(
    r"(?i)(?:password|passwd|pwd|secret|token|api[_-]?key|access[_-]?key|jwt[_-]?secret|private[_-]?key)"
    r"\s*[:=]\s*['\"]?([A-Za-z0-9+/=_\-.]{12,})"
)
ENV_PLACEHOLDER = re.compile(
    r"replace-with-(?:(?:app-db|backup-db|migration-db|readonly-db|redis)-password|at-least-32-random-bytes)"
)
INTERNAL_URL = re.compile(r"(?i)(?:git@|ssh://|https?://(?:192\.168\.|10\.|172\.(?:1[6-9]|2\d|3[01])\.))")
GPL2 = re.compile(r"(?i)GPL[-_ ]?2(?:\.0)?(?!\.1)")
FORCE_PUSH = re.compile(r"(?i)git\s+push\b.*(?:--force\b|-f\b|--force-with-lease\b|\+refs/)")
EXTERNAL_REF = re.compile(r"(?i)git\s+push\b.*(?:refs/t3/|--repo\b)")


def tracked_files() -> list[pathlib.Path]:
    """只返回 git 已跟踪文件，绝不兜底扫描未跟踪的私密本地文件。"""
    try:
        out = subprocess.check_output(
            ["git", "ls-files", "-z"], cwd=ROOT, stderr=subprocess.DEVNULL
        )
    except (OSError, subprocess.CalledProcessError) as exc:
        sys.exit(f"ERROR: 读取 Git 文件清单失败：{exc}")
    if not out:
        sys.exit("ERROR: Git 文件清单为空，无法进行脱敏检查")
    return [ROOT / part.decode("utf-8", errors="replace") for part in out.split(b"\0") if part]


def forbidden_path(rel: str) -> bool:
    posix = rel.replace("\\", "/")
    parts = posix.split("/")
    name = parts[-1]
    if parts[0] in TOP_FORBIDDEN_DIRS or any(posix.startswith(p) for p in FORBIDDEN_PREFIXES):
        return True
    if any(part in NESTED_FORBIDDEN_DIRS for part in parts[:-1]):
        return True
    if name in FORBIDDEN_EXACT or FORBIDDEN_NAME_RE.search(name):
        return True
    if name.lower().endswith(FORBIDDEN_SUFFIX):
        return True
    if name.startswith(".env.") and not name.endswith(".env.example") and not posix.endswith(".env.example"):
        return True
    return False


def scan_text(rel: str, text: str, findings: list[str]) -> None:
    is_manifest = rel.endswith("pom.xml") or rel.endswith("package.json")
    is_push_script = rel == "scripts/push-all.sh"

    for lineno, line in enumerate(text.splitlines(), 1):
        if "ci-allow" in line.lower():
            continue
        loc = f"{rel}:{lineno}"
        if PRIVATE_IP.search(line) or PEM_KEY.search(line):
            findings.append(f"{loc}: 命中内网地址或私钥头")
            continue
        for match in SECRET_ASSIGN.finditer(line):
            value = match.group(1)
            if rel.endswith(".env.example") and ENV_PLACEHOLDER.fullmatch(value):
                continue
            if rel.startswith("backend/src/test/") and value == "test-only-secret-for-unit-verification-32b":
                continue
            if rel.endswith((".ts", ".vue", ".java")) and line[match.end():].startswith("("):
                continue
            findings.append(f"{loc}: 疑似硬编码口令/密钥（键名上下文）")
            break
        if is_manifest:
            if INTERNAL_URL.search(line):
                findings.append(f"{loc}: 依赖清单含内网/私有源地址")
            if GPL2.search(line):
                findings.append(f"{loc}: 依赖清单含 GPL-2.0 声明（与 Apache-2.0 不兼容）")
        if is_push_script:
            if FORCE_PUSH.search(line) or EXTERNAL_REF.search(line):
                findings.append(f"{loc}: 推送脚本含 force 或任意外部 ref 推送")


def main() -> int:
    findings: list[str] = []
    files = tracked_files()
    scanned = 0
    for path in files:
        if not path.is_file():
            continue
        rel = path.relative_to(ROOT).as_posix()
        if forbidden_path(rel):
            findings.append(f"{rel}: 禁止入库的私密文件/构建产物/数据目录")
            continue
        if path.name == "LICENSE":
            continue
        if path.stat().st_size > 2 * 1024 * 1024:
            continue
        if path.suffix not in TEXT_SUFFIX and path.name not in TEXT_EXACT:
            continue
        raw = path.read_bytes()
        if b"\0" in raw:
            continue
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            continue
        scanned += 1
        scan_text(rel, text, findings)

    if not scanned:
        sys.exit("ERROR: 未扫描到任何文本文件")
    if findings:
        print(f"ERROR: 脱敏/公开依赖检查发现 {len(findings)} 项问题：", file=sys.stderr)
        for item in findings:
            print(f"  - {item}", file=sys.stderr)
        return 1
    print(f"OK: 脱敏与公开依赖检查通过（扫描 {scanned} 个文本文件）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
