# 独立备份容器：基于 postgres:16-alpine（自带 pg_dump / psql 客户端）
# 阶段 0 仅提供轻量内部 agent：健康检查、pg_dump 客户端与受限只读连接就绪探测；
# 禁止明文归档与模拟导出，实际加密备份导出在后续阶段实现。
FROM postgres:16-alpine
RUN apk add --no-cache python3 ca-certificates

ENV TZ=Asia/Shanghai \
    BACKUP_AGENT_DIR=/backup \
    BACKUP_AGENT_PORT=8090
WORKDIR /backup
COPY deploy/backup-agent.py /usr/local/bin/itpm-backup-agent.py
RUN chmod 0755 /usr/local/bin/itpm-backup-agent.py \
    && mkdir -p /backup

EXPOSE 8090
# 保留 postgres 官方 entrypoint，便于 scripts/init-db.sh 直接借用本镜像执行 psql；
# 常驻服务启动时由 CMD 拉起内部 agent。
CMD ["python3", "/usr/local/bin/itpm-backup-agent.py"]
