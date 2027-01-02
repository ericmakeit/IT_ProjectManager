# IT 项目管理系统

阶段 0 提供 Vue 3 登录页、Spring Boot 模块化单体、PostgreSQL 初始化与权限脚本、四服务编排和双平台 CI。登录页支持输入校验，不会发送或保存密码。用户认证在阶段 1 接入。

## 快速启动

准备 Docker Compose v2、Bash 和一个独立的 PostgreSQL 14+ 空库，建议使用 PostgreSQL 16。在仓库根目录按[部署说明](deploy/README.md)设置运行配置与一次性初始化凭据。首次从源码启动只需一条命令。

```bash
bash scripts/init-db.sh --start
```

脚本构建镜像、执行 Flyway V1、核对业务表和种子、配置三类账号，最后等待四个服务健康。已初始化的环境只需要运行配置和镜像，后续启动使用下方命令。

```bash
docker compose -f deploy/docker-compose.yml up -d --wait
```

默认访问 [登录页](http://localhost:8080/login) 或 [健康检查](http://localhost:8080/actuator/health)。端口由 `FRONTEND_HTTP_PORT` 控制。仅前端 Nginx 对外提供服务，PostgreSQL 由部署方独立运维。

## 工程导航

| 目录 | 内容 |
| --- | --- |
| [frontend](frontend/) | Node 22.11.0、npm 10.9.0、Vue 3.5、Vite 6、TypeScript 5 和菜单动态路由 |
| [backend](backend/) | Temurin 17、Spring Boot 3.3、Spring Security、MyBatis-Plus 与独立迁移入口 |
| [数据库基线](db/baseline/README.md) | 119 张业务表、迁移差异、来源校验值和[种子断言](db/verify-baseline.sql) |
| [数据库授权](db/security/README.md) | 应用、只读、备份账号，以及成本和利润列隔离 |
| [部署](deploy/README.md) | 环境变量、镜像、启动步骤、健康检查和备份容器边界 |
| [验收说明](docs/stage-0.md) | 阶段 0 验收项目和后续业务约束 |

## 开发与检查

使用上述 JDK、Node 和 npm 版本，并安装 Maven、Git、Bash 4.4+ 和 Python 3.12。在 Python 虚拟环境内安装离线检查所需的解析器。

```bash
python3 -m pip install "pglast==7.25" "PyYAML==6.0.2"
bash scripts/ci-check.sh all
```

[GitHub Actions](.github/workflows/ci.yml) 与 [Gitee Go](.workflow/ci.yml) 执行前后端构建与测试、SQL 和脚本语法校验、敏感信息检查。流水线不连接业务数据库，不构建或推送镜像。

阶段演示使用 `develop`，默认分支保留 `master`。推送前执行 `bash scripts/push-all.sh --preflight`，通过后执行 `bash scripts/push-all.sh` 将当前分支与可达版本标签同步至 Gitee 和 GitHub。两侧初始提交必须永久保留，禁止强制推送。
