#!/usr/bin/env python3
"""阶段 0 备份容器内部 agent（仅 itpm 网络内可达，不映射宿主端口）。

仅提供：
  GET  /healthz            agent 存活与 pg_dump 客户端可用
  GET  /readyz             受限只读数据库连接就绪（pg_read_all_data + 只读事务）
  POST /internal/backups   阶段 0 显式拒绝（禁止明文归档或模拟导出）

不写数据库、不生成任何备份文件、不回显任何凭据。
"""
import json
import os
import subprocess
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("BACKUP_AGENT_PORT", "8090"))


def pg_dump_version():
    proc = subprocess.run(
        ["pg_dump", "--version"],
        capture_output=True,
        text=True,
        timeout=5,
        check=True,
    )
    return proc.stdout.strip().splitlines()[-1]


def read_only_ready():
    """以只读事务验证备份账号具备 pg_read_all_data 只读全库权限。"""
    required = ("DB_HOST", "DB_PORT", "DB_NAME", "BACKUP_DB_USER", "BACKUP_DB_PASSWORD")
    if any(not os.environ.get(k) for k in required):
        return False, "credentials_not_configured"

    child_env = os.environ.copy()
    child_env["PGPASSWORD"] = os.environ["BACKUP_DB_PASSWORD"]
    child_env["PGOPTIONS"] = "-c default_transaction_read_only=on"
    cmd = [
        "psql", "-X", "-q", "-t", "-A", "-v", "ON_ERROR_STOP=1",
        "-h", os.environ["DB_HOST"],
        "-p", os.environ["DB_PORT"],
        "-d", os.environ["DB_NAME"],
        "-U", os.environ["BACKUP_DB_USER"],
        "-c", "SELECT pg_has_role(current_user, 'pg_read_all_data', 'MEMBER')",
    ]
    try:
        proc = subprocess.run(cmd, env=child_env, capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return False, "readonly_probe_failed"
    if proc.returncode != 0:
        return False, "readonly_probe_failed"
    if proc.stdout.strip() != "t":
        return False, "read_all_data_required"
    return True, "ok"


class Handler(BaseHTTPRequestHandler):
    server_version = "itpm-backup-agent/0"

    def _send(self, status, payload):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/healthz":
            try:
                version = pg_dump_version()
            except (OSError, subprocess.SubprocessError):
                self._send(503, {"status": "unhealthy", "reason": "pg_dump_client_unavailable"})
                return
            self._send(200, {"status": "ok", "stage": "0", "pg_dump": version})
            return
        if self.path == "/readyz":
            ok, reason = read_only_ready()
            self._send(200 if ok else 503, {"ready": ok, "reason": reason})
            return
        self._send(404, {"error": "not_found"})

    def do_POST(self):
        if self.path == "/internal/backups":
            # 阶段 0 严禁明文归档或模拟导出；加密归档与 agent 导出在后续阶段实现。
            self._send(501, {
                "error": "not_implemented",
                "stage": "0",
                "reason": "encrypted_archive_required; plaintext_or_simulated_export_forbidden",
            })
            return
        self._send(404, {"error": "not_found"})

    def log_message(self, fmt, *args):
        # 仅记录访问路径与状态码，不记录请求体与任何凭据
        pass


if __name__ == "__main__":
    server = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
