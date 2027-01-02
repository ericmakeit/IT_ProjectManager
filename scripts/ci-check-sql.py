#!/usr/bin/env python3
"""CI SQL 语法检查（阶段 0）。

在内存中替换 psql 变量，离线检查迁移、授权和验收 SQL。
"""
from __future__ import annotations

import argparse
import pathlib
import re
import sys

try:
    from pglast import parse_sql, parse_plpgsql
    from pglast.ast import DoStmt
    from pglast.stream import RawStream
    from pglast.parser import ParseError
except ImportError as exc:  # pragma: no cover - 依赖由 CI 安装
    sys.exit(f'ERROR: 缺少公开工具 pglast（pip install pglast==7.25）：{exc}')

ROOT = pathlib.Path(__file__).resolve().parent.parent
MIGRATIONS = ROOT / "backend/src/main/resources/db/migration"
PSQL_META = re.compile(r"(?m)^[ \t]*\\(?:set[ \t]+\w+(?:[ \t]+on)?|getenv[ \t]+\w+[ \t]+\w+)[ \t]*$")


def rel_label(path: pathlib.Path) -> str:
    try:
        return path.relative_to(ROOT).as_posix()
    except ValueError:
        return str(path)


def check_file(path: pathlib.Path) -> bool:
    if not path.is_file():
        print(f"ERROR: 缺少 SQL 文件：{rel_label(path)}", file=sys.stderr)
        return False
    raw = path.read_bytes()
    rel = rel_label(path)
    if b"\r" in raw:
        print(f"ERROR: {rel} 含 CR，SQL 必须为 LF", file=sys.stderr)
        return False
    text = raw.decode("utf-8")
    if not text.strip():
        print(f"ERROR: {rel} 为空 SQL 文件", file=sys.stderr)
        return False

    # 仅处理授权脚本已支持的元命令，未知命令交由解析器报错。
    if path.parent != MIGRATIONS:
        text = re.sub(r":'\w+'", "'ci_value'", PSQL_META.sub("", text))

    try:
        statements = parse_sql(text)
        for statement in statements:
            if isinstance(statement.stmt, DoStmt):
                parse_plpgsql(RawStream()(statement.stmt))
    except ParseError as exc:
        print(f"ERROR: {rel} pglast 解析失败：{exc}", file=sys.stderr)
        return False
    if not statements:
        print(f"ERROR: {rel} 未解析出任何 SQL 语句", file=sys.stderr)
        return False
    print(f"[OK] {rel}: pglast 解析通过（{len(statements)} 条语句）")
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--file", action="append", default=[], help="仅校验指定 SQL 文件（可重复）")
    args = parser.parse_args()

    if args.file:
        targets = [pathlib.Path(p).resolve() for p in args.file]
    else:
        targets = sorted({MIGRATIONS / "V1__baseline.sql", *MIGRATIONS.glob("V*__*.sql")})
        targets.extend(ROOT / "db" / name for name in (
            "verify-baseline.sql", "security/provision.sql", "security/verify.sql"
        ))

    ok = True
    for path in targets:
        ok = check_file(path) and ok
    if not ok:
        return 1
    print("OK: SQL 语法检查通过")
    return 0


if __name__ == "__main__":
    sys.exit(main())
