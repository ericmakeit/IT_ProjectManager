# 阶段 0：数据库最小权限账号与敏感列隔离

适用：PostgreSQL 14+，V1 全量 Flyway 基线迁移完成后，由数据库管理员执行。仅配置账号与权限，不改表结构、不新增表、不建新 schema、不重置已有账号口令。

## 文件

- `provision.sql`：创建/标记三个账号、收敛 public 默认权限、建立列级 SELECT 白名单与 `public.itpm_*` 安全视图/函数。
- `verify.sql`：目录级 + 权限级验收（不打印口令、不修改对象）。

## 用法

```bash
export DB_USER=... DB_PASSWORD=...
export RO_DB_USER=... RO_DB_PASSWORD=...
export BACKUP_DB_USER=... BACKUP_DB_PASSWORD=...
psql -X -v ON_ERROR_STOP=1 -f db/security/provision.sql
psql -X -v ON_ERROR_STOP=1 -f db/security/verify.sql
```

建议以执行 V1 迁移的同一平台超级账号运行（授予 `pg_read_all_data` 需超级用户）；避免执行期间开启 `log_statement = 'all'`（默认 `none`/`ddl` 时口令不落服务器日志）。口令只经 `\getenv` 读取并写入事务级 GUC，事务结束即清除；脚本不回显口令。空值、重名、与当前执行角色同名、已存在的高权或持对象账号均会中止。

**账号安全标记与幂等**：新建账号时写入角色级 GUC `itpm.provisioned=itpm-stage0:<当前库名>`。重跑时仅接受带本应用本库标记的账号，拒绝承接已有其他库/其他应用账号或跨账号复用；不重置口令、不改动其他账号。

## 权限模型

| 账号 | 权限 |
|---|---|
| `DB_USER` | 业务表 `INSERT`/`UPDATE`（实际 SQL 明确只追加的 10 张表仅 `INSERT`），无 `DELETE`/`TRUNCATE`/DDL；非敏感列列级 `SELECT`，敏感列经安全视图按权限码返回 |
| `RO_DB_USER` | 非敏感列列级 `SELECT`（额外禁止 `sys_user.password_hash`、`sys_user.id_card_no`、`sys_company.bank_account`、`sys_company.tax_no`）+ 安全视图；无写权；自设 `itpm.perm_codes` 不能提权 |
| `BACKUP_DB_USER` | `pg_read_all_data` 只读全库，供 `pg_dump`；业务进程不持有 |

**仅 public schema**：安全函数为 `public.itpm_current_perm_codes()` / `public.itpm_can_see(text)`，安全视图为 `public.itpm_v_<表名>`；逐视图授权，绝不 `GRANT ... ON ALL TABLES IN SCHEMA public`。`public.itpm_can_see(text)` 显式授予应用与只读 `EXECUTE`（无 GRANT OPTION），只读会话受 `session_user` 约束无法改变权限。Flyway 历史表（`flyway%`）对应用与只读零权限。

**列级隔离**：基表上绝不授予表级 `SELECT`（会覆盖列级 `REVOKE`），只按非敏感列生成列级 `GRANT`；敏感列在 `provision.sql` 的 `v_sensitive` 映射中集中维护（COST / QUOTE / ADDON / FIN / POLICY 五组），未授权时安全视图返回 `NULL`。采购单、发票单价、取价快照等可反推字段均归入 COST/FIN，报价员不可见。

**可信边界**：仅应用登录会话（`session_user = DB_USER`）可通过 `SET LOCAL itpm.perm_codes` 声明逗号分隔权限码；白名单固化在 `public.itpm_can_see()` 内，不读 `sys_permission` 表、不授予系统管理员。后端须在鉴权后为该变量赋值，禁止把用户输入直接写入该变量。

- `COST`（`PERM-0002/0004/0005`）：成本单价、成本合计、基础利润率、利润构成、含成本快照、采购与发票单价。
- `QUOTE`（`PERM-0002/0004/0005/0012`）：对外报价单价、金额、合计与合同/预算等销售侧金额。
- `ADDON`（`PERM-0002/0004/0005/0012`）：附加利润率；报价员不可见成本单价与基础利润率。
- `FIN`（`PERM-0002/0004/0005/0011`）：发票、税务、管理费分摊与财务对账金额，排除报价员。
- `POLICY`（`PERM-0002/0004`）：利润率上下限、红线、升级幅度与授权配置。

应用查询敏感列时应使用 `public.itpm_v_<表名>`；`SELECT * FROM public.<表名>` 会因缺少列级权限而失败。

## 会话级功能验收（可选）

`verify.sql` 以目录和 `has_*_privilege` 验收；如需在有数据的库中验证权限码效果，以应用账号连接执行：

```bash
PGPASSWORD="$DB_PASSWORD" psql -X -v ON_ERROR_STOP=1 -U "$DB_USER" -c \
  "BEGIN; SET LOCAL itpm.perm_codes='PERM-0012'; SELECT addon_profit_rate, base_profit_rate, cost_unit_price FROM public.itpm_v_boq_quotation_item LIMIT 1; ROLLBACK;"
```

预期：`addon_profit_rate` 有值，`base_profit_rate` 与 `cost_unit_price` 为 `NULL`。切换为 `PERM-0004` 后三者均有值；以 `RO_DB_USER` 设置任意 `itpm.perm_codes` 后三者均为 `NULL`。
