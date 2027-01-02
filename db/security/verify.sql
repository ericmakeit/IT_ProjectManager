-- ============================================================================
-- IT 项目管理系统　阶段 0 权限验收脚本（PostgreSQL 14+）
-- ============================================================================
-- 前置：V1 全量 Flyway 基线迁移与 db/security/provision.sql 已执行。
-- 用法（与 provision.sql 同一组环境变量，以平台/迁移账号执行）：
--   psql -X -v ON_ERROR_STOP=1 -f db/security/verify.sql
--
-- 验收内容：三账号安全标记与最小权限、public-only（无跨 schema）、PUBLIC/默认权限收敛、
--           Flyway 历史表零权限、列级 SELECT 白名单（禁止表级 SELECT）、只读敏感列禁用、
--           10 张实际只追加表保护、备份只读、public.itpm_* 安全视图与可信边界。
-- 本脚本不打印口令，不修改任何业务对象；全部通过输出 OK，否则抛出异常。
-- ============================================================================

\set ON_ERROR_STOP on
\set w_app_role
\set w_ro_role
\set w_backup_role
\getenv w_app_role DB_USER
\getenv w_ro_role RO_DB_USER
\getenv w_backup_role BACKUP_DB_USER

BEGIN;

SELECT count(*) AS loaded_role_names
FROM (VALUES
  (set_config('itpm_prov.verify_app_role', :'w_app_role', true)),
  (set_config('itpm_prov.verify_ro_role', :'w_ro_role', true)),
  (set_config('itpm_prov.verify_backup_role', :'w_backup_role', true))
) AS t(v);

DO $verify$
DECLARE
  v_app_role    text := btrim(current_setting('itpm_prov.verify_app_role', true));
  v_ro_role     text := btrim(current_setting('itpm_prov.verify_ro_role', true));
  v_backup_role text := btrim(current_setting('itpm_prov.verify_backup_role', true));
  v_marker      text := 'itpm.provisioned=itpm-stage0:' || current_database();
  v_err         text[] := ARRAY[]::text[];
  v_roles       text[] := ARRAY[v_app_role, v_ro_role, v_backup_role];
  -- 实际迁移 SQL 中注释明确「只追加」的 10 张表
  v_append_only text[] := ARRAY[
    'sys_setting_log','sys_audit_log','pm_project_status_log','cost_import_log',
    'cost_price_history','boq_price_snapshot','boq_profit_log','boq_profit_limit_log',
    'fin_finance_sync','inv_stock_ledger'
  ];
  v_ro_deny     jsonb := '{
    "sys_user": ["password_hash","id_card_no"],
    "sys_company": ["bank_account","tax_no"]
  }'::jsonb;
  v_critical    jsonb := '{
    "boq_quotation": ["cost_total_amount","cost_material_amount","cost_equipment_amount","cost_labor_amount","base_profit_rate","addon_profit_rate","profit_amount","actual_profit_rate","profit_rate","profit_policy_snapshot"],
    "boq_quotation_item": ["cost_material_price","cost_labor_price","cost_unit_price","cost_amount","base_profit_rate","addon_profit_rate","profit_rate","profit_amount","profit_calc_detail","price_snapshot","price_select_reason"],
    "cost_price_item": ["unit_price","price_min","price_max"],
    "cost_labor_item": ["unit_price"],
    "cost_price_history": ["unit_price"],
    "boq_price_snapshot": ["snapshot_unit_price"],
    "boq_profit_mode_setting": ["default_rate","min_rate","max_rate","limit_match_snapshot"],
    "boq_profit_limit_default": ["default_rate_default","min_rate_default","max_rate_default"],
    "boq_profit_escalation": ["before_min_rate","after_max_rate"],
    "fin_profit_statement": ["cost_total","gross_profit","gross_margin"],
    "fin_four_calc": ["cost_amount","gross_profit"],
    "fin_invoice": ["amount_excl_tax","amount_incl_tax"],
    "fin_invoice_item": ["unit_price","amount_excl_tax"],
    "inv_stock": ["unit_price","stock_amount"],
    "inv_stock_ledger": ["unit_price","amount"],
    "pm_purchase_order": ["total_amount"],
    "pm_purchase_order_item": ["unit_price","cost_price_diff"],
    "sys_audit_log": ["before_value","after_value"]
  }'::jsonb;
  r      record;
  v_tbl  text;
  v_col  text;
  v_crit text;
  t      text;
  v_flyway_cnt integer;
BEGIN
  IF v_app_role IS NULL OR v_app_role = '' OR v_ro_role IS NULL OR v_ro_role = ''
     OR v_backup_role IS NULL OR v_backup_role = '' THEN
    RAISE EXCEPTION '缺少 DB_USER/RO_DB_USER/BACKUP_DB_USER 环境变量';
  END IF;

  -- 0. 仅 public schema，不建多 schema
  IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'itpm_secure') THEN
    v_err := array_append(v_err, '存在跨 schema 的 itpm_secure');
  END IF;

  -- 1. 角色属性、安全标记与最小权限
  FOR r IN SELECT * FROM pg_roles WHERE rolname = ANY(v_roles) LOOP
    IF NOT r.rolcanlogin OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole
       OR r.rolreplication OR r.rolbypassrls THEN
      v_err := array_append(v_err, '角色属性不合规：' || r.rolname);
    END IF;
    IF r.rolconfig IS NULL OR NOT (v_marker = ANY(r.rolconfig)) THEN
      v_err := array_append(v_err, '角色缺少本应用本库安全标记：' || r.rolname);
    END IF;
    IF NOT has_database_privilege(r.rolname, current_database(), 'CONNECT')
       OR has_database_privilege(r.rolname, current_database(), 'TEMP')
       OR has_database_privilege(r.rolname, current_database(), 'CREATE') THEN
      v_err := array_append(v_err, '数据库权限不合规：' || r.rolname);
    END IF;
    IF NOT has_schema_privilege(r.rolname, 'public', 'USAGE')
       OR has_schema_privilege(r.rolname, 'public', 'CREATE') THEN
      v_err := array_append(v_err, 'schema 权限不合规：' || r.rolname);
    END IF;
  END LOOP;
  IF (SELECT count(*) FROM pg_roles WHERE rolname = ANY(v_roles)) <> 3 THEN
    v_err := array_append(v_err, '三账号未全部存在');
  END IF;

  IF v_app_role = v_ro_role OR v_app_role = v_backup_role OR v_ro_role = v_backup_role THEN
    v_err := array_append(v_err, '三账号名重复');
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_roles p
    WHERE p.rolname IN ('pg_read_all_data','pg_write_all_data','pg_read_all_settings',
                        'pg_read_all_stats','pg_stat_scan_tables','pg_monitor',
                        'pg_read_server_files','pg_write_server_files',
                        'pg_execute_server_program','pg_signal_backend',
                        'pg_create_subscription','pg_checkpoint')
      AND (pg_has_role(v_app_role, p.oid, 'MEMBER') OR pg_has_role(v_ro_role, p.oid, 'MEMBER'))
  ) THEN
    v_err := array_append(v_err, '应用/只读账号属于高权限角色组');
  END IF;
  IF NOT pg_has_role(v_backup_role, 'pg_read_all_data', 'MEMBER') THEN
    v_err := array_append(v_err, '备份账号未授予 pg_read_all_data');
  END IF;

  -- 2. PUBLIC 与默认权限收敛
  IF EXISTS (
    SELECT 1 FROM pg_namespace n, LATERAL aclexplode(n.nspacl) a
    WHERE n.nspname = 'public' AND a.grantee = 0
  ) THEN
    v_err := array_append(v_err, 'public schema 仍向 PUBLIC 授予权限');
  END IF;
  IF (SELECT datacl FROM pg_database WHERE datname = current_database()) IS NULL
     OR EXISTS (
       SELECT 1 FROM pg_database d, LATERAL aclexplode(d.datacl) a
       WHERE d.datname = current_database() AND a.grantee = 0
         AND a.privilege_type IN ('CREATE','TEMP','CONNECT')
     ) THEN
    v_err := array_append(v_err, '数据库仍向 PUBLIC 授予默认权限');
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_default_acl d
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
    WHERE n.nspname = 'public' AND d.defaclobjtype = 'r' AND d.defaclacl IS NOT NULL
      AND EXISTS (
        SELECT 1 FROM aclexplode(d.defaclacl) a
        WHERE a.grantee = 0 OR a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY(v_roles))
      )
  ) THEN
    v_err := array_append(v_err, 'public 表默认权限未收敛');
  END IF;

  -- 3. 逐表验收：Flyway 独立隔离；禁止表级 SELECT；列级白名单；写权限；只追加表
  SELECT count(*) INTO v_flyway_cnt
  FROM pg_class c
  WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
    AND c.relname LIKE 'flyway%';
  IF v_flyway_cnt = 0 THEN
    v_err := array_append(v_err, '未发现 Flyway 历史表（前提：V1 全量 Flyway 已执行）');
  END IF;

  FOR r IN
    SELECT c.relname
    FROM pg_class c
    WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
    ORDER BY c.relname
  LOOP
    t := 'public.' || r.relname;
    IF r.relname LIKE 'flyway%' THEN
      IF has_any_column_privilege(v_app_role, t, 'SELECT')
         OR has_any_column_privilege(v_ro_role, t, 'SELECT')
         OR has_table_privilege(v_app_role, t, 'SELECT')
         OR has_table_privilege(v_ro_role, t, 'SELECT')
         OR has_table_privilege(v_app_role, t, 'INSERT')
         OR has_table_privilege(v_app_role, t, 'UPDATE')
         OR has_table_privilege(v_app_role, t, 'DELETE')
         OR has_table_privilege(v_app_role, t, 'TRUNCATE')
         OR has_table_privilege(v_ro_role, t, 'INSERT')
         OR has_table_privilege(v_ro_role, t, 'UPDATE')
         OR has_table_privilege(v_ro_role, t, 'DELETE')
         OR has_table_privilege(v_ro_role, t, 'TRUNCATE') THEN
        v_err := array_append(v_err, 'Flyway 元数据表未隔离：' || t);
      END IF;
      CONTINUE;
    END IF;
    IF has_table_privilege(v_app_role, t, 'SELECT')
       OR has_table_privilege(v_ro_role, t, 'SELECT') THEN
      v_err := array_append(v_err, '存在表级 SELECT，会覆盖列级 REVOKE：' || t);
    END IF;
    IF NOT has_column_privilege(v_app_role, t, 'id', 'SELECT')
       OR NOT has_column_privilege(v_ro_role, t, 'id', 'SELECT') THEN
      v_err := array_append(v_err, '非敏感列白名单缺失：' || t);
    END IF;
    IF has_table_privilege(v_app_role, t, 'DELETE')
       OR has_table_privilege(v_app_role, t, 'TRUNCATE')
       OR has_table_privilege(v_ro_role, t, 'INSERT')
       OR has_table_privilege(v_ro_role, t, 'UPDATE')
       OR has_table_privilege(v_ro_role, t, 'DELETE')
       OR has_table_privilege(v_ro_role, t, 'TRUNCATE')
       OR has_table_privilege(v_backup_role, t, 'INSERT')
       OR has_table_privilege(v_backup_role, t, 'UPDATE')
       OR has_table_privilege(v_backup_role, t, 'DELETE')
       OR has_table_privilege(v_backup_role, t, 'TRUNCATE') THEN
      v_err := array_append(v_err, '写权限越界：' || t);
    END IF;
    IF r.relname = ANY(v_append_only) THEN
      IF NOT has_table_privilege(v_app_role, t, 'INSERT')
         OR has_table_privilege(v_app_role, t, 'UPDATE') THEN
        v_err := array_append(v_err, '只追加表写权限不合规：' || t);
      END IF;
    ELSE
      IF NOT has_table_privilege(v_app_role, t, 'INSERT')
         OR NOT has_table_privilege(v_app_role, t, 'UPDATE') THEN
        v_err := array_append(v_err, '业务表写权限不足：' || t);
      END IF;
    END IF;
  END LOOP;

  -- 只读账号禁止读取口令哈希/身份证/银行账号/税号
  FOR v_tbl, v_crit IN SELECT * FROM jsonb_each_text(v_ro_deny) LOOP
    FOR v_col IN SELECT jsonb_array_elements_text(v_ro_deny -> v_tbl) LOOP
      IF has_column_privilege(v_ro_role, 'public.' || v_tbl, v_col, 'SELECT') THEN
        v_err := array_append(v_err, '只读账号可读取敏感列：' || v_tbl || '.' || v_col);
      END IF;
      IF NOT has_column_privilege(v_app_role, 'public.' || v_tbl, v_col, 'SELECT') THEN
        v_err := array_append(v_err, '应用账号缺少业务列：' || v_tbl || '.' || v_col);
      END IF;
    END LOOP;
  END LOOP;

  -- 4. 敏感列与 public.itpm_v_<表名> 安全视图（逐视图授权，不覆盖所有 public 视图）
  FOR v_tbl, v_crit IN SELECT * FROM jsonb_each_text(v_critical) LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_class v
      JOIN pg_namespace n ON n.oid = v.relnamespace
      WHERE n.nspname = 'public' AND v.relname::text = 'itpm_v_' || v_tbl AND v.relkind = 'v'
    ) THEN
      v_err := array_append(v_err, '缺少安全视图：public.itpm_v_' || v_tbl);
    END IF;
    IF NOT has_table_privilege(v_app_role, 'public.itpm_v_' || v_tbl, 'SELECT')
       OR NOT has_table_privilege(v_ro_role, 'public.itpm_v_' || v_tbl, 'SELECT') THEN
      v_err := array_append(v_err, '安全视图 SELECT 未授权：itpm_v_' || v_tbl);
    END IF;
    FOR v_col IN SELECT jsonb_array_elements_text(v_critical -> v_tbl) LOOP
      IF has_column_privilege(v_app_role, 'public.' || v_tbl, v_col, 'SELECT')
         OR has_column_privilege(v_ro_role, 'public.' || v_tbl, v_col, 'SELECT') THEN
        v_err := array_append(v_err, '敏感列未被列级屏蔽：' || v_tbl || '.' || v_col);
      END IF;
      IF NOT has_column_privilege(v_backup_role, 'public.' || v_tbl, v_col, 'SELECT') THEN
        v_err := array_append(v_err, '备份账号无法读取全库列：' || v_tbl || '.' || v_col);
      END IF;
    END LOOP;
  END LOOP;

  FOR r IN
    SELECT c.relname
    FROM pg_class c
    WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'v'
      AND NOT starts_with(c.relname::text, 'itpm_v_')
  LOOP
    IF has_table_privilege(v_app_role, 'public.' || r.relname, 'SELECT')
       OR has_table_privilege(v_ro_role, 'public.' || r.relname, 'SELECT') THEN
      v_err := array_append(v_err, '非 itpm 安全视图被误授权：public.' || r.relname);
    END IF;
  END LOOP;

  -- 5. 可信会话边界：public.itpm_* 函数 SECURITY DEFINER、search_path 固化、
  --    PUBLIC 无 EXECUTE、app/ro 显式获授 itpm_can_see EXECUTE 且无 GRANT OPTION、
  --    COST 组不含 PERM-0001
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'itpm_current_perm_codes'
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=pg_catalog, public, pg_temp']
      AND position('session_user::text <> ' || quote_literal(v_app_role) IN p.prosrc) > 0
  ) THEN
    v_err := array_append(v_err, 'itpm_current_perm_codes 可信边界不符合预期');
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'itpm_can_see'
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=pg_catalog, public, pg_temp']
      AND position('PERM-0001' IN p.prosrc) = 0
      AND position('ARRAY[''PERM-0002'',''PERM-0004'',''PERM-0005'']' IN p.prosrc) > 0
  ) THEN
    v_err := array_append(v_err, 'itpm_can_see 权限码白名单不符合预期');
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname IN ('itpm_current_perm_codes','itpm_can_see')
      AND (NOT p.prosecdef OR EXISTS (
        SELECT 1 FROM aclexplode(p.proacl) a WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'
      ))
  ) THEN
    v_err := array_append(v_err, '安全函数 SECURITY DEFINER 或 PUBLIC EXECUTE 收敛失败');
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'itpm_can_see'
      AND (
        NOT EXISTS (
          SELECT 1 FROM aclexplode(p.proacl) a
          WHERE a.grantee = (SELECT oid FROM pg_roles WHERE rolname = v_app_role)
            AND a.privilege_type = 'EXECUTE' AND NOT a.is_grantable
        )
        OR NOT EXISTS (
          SELECT 1 FROM aclexplode(p.proacl) a
          WHERE a.grantee = (SELECT oid FROM pg_roles WHERE rolname = v_ro_role)
            AND a.privilege_type = 'EXECUTE' AND NOT a.is_grantable
        )
      )
  ) THEN
    v_err := array_append(v_err, 'itpm_can_see EXECUTE 未按预期授予 app/ro（或含 GRANT OPTION）');
  END IF;

  -- 非应用会话即使设置高权 perm_codes，也必须看不到 COST 组数据
  IF has_function_privilege(current_user, 'public.itpm_can_see(text)', 'EXECUTE') THEN
    PERFORM set_config('itpm.perm_codes', 'PERM-0001,PERM-0002,PERM-0004,PERM-0005', true);
    IF public.itpm_can_see('COST') THEN
      v_err := array_append(v_err, '非应用会话通过 perm_codes 提权成功');
    END IF;
    PERFORM set_config('itpm.perm_codes', '', true);
  END IF;

  IF cardinality(v_err) > 0 THEN
    RAISE EXCEPTION '验收失败（% 项）：%', cardinality(v_err), array_to_string(v_err, '；');
  END IF;

  RAISE NOTICE 'OK：三账号标记、public-only、Flyway 隔离、列级白名单、安全视图与可信边界均通过验收';
END
$verify$;

COMMIT;
