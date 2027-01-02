-- ============================================================================
-- IT 项目管理系统　阶段 0：最小权限账号与列级安全隔离（PostgreSQL 14+）
-- ============================================================================
-- 前置：V1 全量 Flyway 基线迁移已完成；以平台/迁移超级账号执行本脚本。
-- 用法：
--   export DB_USER=... DB_PASSWORD=... RO_DB_USER=... RO_DB_PASSWORD=... \
--          BACKUP_DB_USER=... BACKUP_DB_PASSWORD=...
--   psql -X -v ON_ERROR_STOP=1 -f db/security/provision.sql
--
-- 设计要点：
--   1. 仅使用 public schema（开发说明五（一）），安全函数与视图一律 public.itpm_* 前缀；
--      不建其他 schema、不改表结构、不新增表。
--   2. 幂等：新授账号写入角色级安全标记 itpm.provisioned；重跑必须有本库标记才继续，
--      拒绝接管已有其他账号或跨库复用，不重置已存在账号口令、不改动其他账号。
--   3. 列级 SELECT 白名单 + 安全视图：基表上绝不授予表级 SELECT（会覆盖列级 REVOKE）；
--      敏感列由 public.itpm_v_<表名> 定义者权限视图按可信会话权限码返回真值或 NULL。
--   4. 可信边界：仅应用登录会话（session_user = DB_USER）可通过
--      SET LOCAL itpm.perm_codes 声明权限码；只读/备份账号设置该变量也不能提权。
--      权限码白名单固化在 SECURITY DEFINER 函数内，不读 sys_permission 表。
--   5. 应用账号仅 INSERT/UPDATE（明确的 10 张只追加表仅 INSERT），无 DELETE/TRUNCATE/DDL；
--      Flyway 历史表对应用/只读零权限；备份账号通过 pg_read_all_data 只读全库。
--   6. 不内置真实库名、角色名、内网地址与口令；口令仅经 \getenv 读取，不在命令行或输出中打印。
-- ============================================================================

\set ON_ERROR_STOP on
\set v_app_role
\set v_app_pass
\set v_ro_role
\set v_ro_pass
\set v_backup_role
\set v_backup_pass
\getenv v_app_role DB_USER
\getenv v_app_pass DB_PASSWORD
\getenv v_ro_role RO_DB_USER
\getenv v_ro_pass RO_DB_PASSWORD
\getenv v_backup_role BACKUP_DB_USER
\getenv v_backup_pass BACKUP_DB_PASSWORD

BEGIN;

-- 仅回显计数，不回显任何口令；事务级 GUC 在 COMMIT 后自动消失
SELECT count(*) AS loaded_env
FROM (VALUES
  (set_config('itpm_prov.app_role', :'v_app_role', true)),
  (set_config('itpm_prov.app_pass', :'v_app_pass', true)),
  (set_config('itpm_prov.ro_role', :'v_ro_role', true)),
  (set_config('itpm_prov.ro_pass', :'v_ro_pass', true)),
  (set_config('itpm_prov.backup_role', :'v_backup_role', true)),
  (set_config('itpm_prov.backup_pass', :'v_backup_pass', true))
) AS t(v);

-- ----------------------------------------------------------------------------
-- 1. 校验入参、创建/标记三个账号、收敛 public 默认权限、建立可信函数
-- ----------------------------------------------------------------------------
DO $prov$
DECLARE
  v_app_role    text := btrim(current_setting('itpm_prov.app_role', true));
  v_app_pass    text := current_setting('itpm_prov.app_pass', true);
  v_ro_role     text := btrim(current_setting('itpm_prov.ro_role', true));
  v_ro_pass     text := current_setting('itpm_prov.ro_pass', true);
  v_backup_role text := btrim(current_setting('itpm_prov.backup_role', true));
  v_backup_pass text := current_setting('itpm_prov.backup_pass', true);
  v_marker      text := 'itpm.provisioned=itpm-stage0:' || current_database();
  v_names       text[];
  v_name        text;
  v_rol         record;
  r             record;
BEGIN
  IF current_setting('server_version_num')::integer < 140000 THEN
    RAISE EXCEPTION '需要 PostgreSQL 14+（当前 %）', current_setting('server_version');
  END IF;

  IF v_app_role IS NULL OR v_app_role = '' OR v_app_pass IS NULL OR v_app_pass = ''
     OR v_ro_role IS NULL OR v_ro_role = '' OR v_ro_pass IS NULL OR v_ro_pass = ''
     OR v_backup_role IS NULL OR v_backup_role = '' OR v_backup_pass IS NULL OR v_backup_pass = '' THEN
    RAISE EXCEPTION 'DB_USER/DB_PASSWORD/RO_DB_USER/RO_DB_PASSWORD/BACKUP_DB_USER/BACKUP_DB_PASSWORD 均不得为空';
  END IF;

  IF v_app_role = v_ro_role OR v_app_role = v_backup_role OR v_ro_role = v_backup_role THEN
    RAISE EXCEPTION '三个账号名不得相同';
  END IF;
  IF v_app_role = current_user OR v_ro_role = current_user OR v_backup_role = current_user THEN
    RAISE EXCEPTION '账号名不得与当前执行角色 % 相同', current_user;
  END IF;

  v_names := ARRAY[v_app_role, v_ro_role, v_backup_role];
  FOREACH v_name IN ARRAY v_names LOOP
    IF v_name ~* '^pg_' OR v_name ~* '^itpm_' THEN
      RAISE EXCEPTION '账号名不得使用保留前缀 pg_/itpm_：%', v_name;
    END IF;
  END LOOP;

  -- 已存在角色：必须带本库安全标记，否则拒绝承接（不接管其他库/其他应用账号或跨账号复用）
  FOR r IN
    SELECT role_name, role_pass
    FROM (VALUES
      (v_app_role, v_app_pass),
      (v_ro_role, v_ro_pass),
      (v_backup_role, v_backup_pass)
    ) AS x(role_name, role_pass)
  LOOP
    SELECT * INTO v_rol FROM pg_roles WHERE rolname = r.role_name;
    IF FOUND THEN
      IF v_rol.rolsuper OR v_rol.rolcreatedb OR v_rol.rolcreaterole
         OR v_rol.rolreplication OR v_rol.rolbypassrls OR NOT v_rol.rolcanlogin THEN
        RAISE EXCEPTION '角色 % 已存在且具备高权限或非 LOGIN，拒绝接管', r.role_name;
      END IF;
      IF v_rol.rolconfig IS NULL OR NOT (v_marker = ANY(v_rol.rolconfig)) THEN
        RAISE EXCEPTION '角色 % 已存在但无本应用本库安全标记，拒绝承接或跨账号复用', r.role_name;
      END IF;
      IF EXISTS (
        SELECT 1
        FROM pg_roles p
        WHERE (p.rolname IN (
                 'pg_read_all_data', 'pg_write_all_data', 'pg_read_all_settings',
                 'pg_read_all_stats', 'pg_stat_scan_tables', 'pg_monitor',
                 'pg_read_server_files', 'pg_write_server_files',
                 'pg_execute_server_program', 'pg_signal_backend',
                 'pg_create_subscription', 'pg_checkpoint')
               OR p.rolsuper OR p.rolcreatedb OR p.rolcreaterole
               OR p.rolreplication OR p.rolbypassrls)
          AND pg_has_role(v_rol.oid, p.oid, 'MEMBER')
          AND NOT (r.role_name = v_backup_role AND p.rolname = 'pg_read_all_data')
      ) THEN
        RAISE EXCEPTION '角色 % 属于高权限角色组，拒绝接管', r.role_name;
      END IF;
      IF EXISTS (
        SELECT 1 FROM pg_class c
        WHERE c.relowner = v_rol.oid AND c.relnamespace = 'public'::regnamespace
      ) THEN
        RAISE EXCEPTION '角色 % 拥有 public 对象，拒绝接管', r.role_name;
      END IF;
    ELSE
      EXECUTE format('CREATE ROLE %I LOGIN PASSWORD %L', r.role_name, r.role_pass);
      EXECUTE format('ALTER ROLE %I SET itpm.provisioned = %L',
                     r.role_name, 'itpm-stage0:' || current_database());
    END IF;
  END LOOP;

  -- 口令已使用完毕，立即清除会话中的口令型 GUC
  PERFORM set_config('itpm_prov.app_pass', '', true);
  PERFORM set_config('itpm_prov.ro_pass', '', true);
  PERFORM set_config('itpm_prov.backup_pass', '', true);

  -- 收敛 PUBLIC 与默认权限（禁止 public 建对象、禁止未来新建表默认授予表级 SELECT）
  REVOKE ALL ON SCHEMA public FROM PUBLIC;
  EXECUTE format('REVOKE ALL ON DATABASE %I FROM PUBLIC', current_database());
  EXECUTE format('GRANT CONNECT ON DATABASE %I TO %I, %I, %I',
                 current_database(), v_app_role, v_ro_role, v_backup_role);
  EXECUTE format('GRANT USAGE ON SCHEMA public TO %I, %I, %I',
                 v_app_role, v_ro_role, v_backup_role);
  REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
  REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC;
  REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC;
  EXECUTE format('ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM PUBLIC, %I, %I, %I',
                 v_app_role, v_ro_role, v_backup_role);
  EXECUTE format('ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM PUBLIC, %I, %I, %I',
                 v_app_role, v_ro_role, v_backup_role);
  EXECUTE format('ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON FUNCTIONS FROM PUBLIC, %I, %I, %I',
                 v_app_role, v_ro_role, v_backup_role);

  -- 备份账号只读全库（PG14+ pg_read_all_data，供 pg_dump）
  EXECUTE format('GRANT pg_read_all_data TO %I', v_backup_role);

  -- 可信会话权限码读取函数（全部落在 public）
  EXECUTE format($ddl$
CREATE OR REPLACE FUNCTION public.itpm_current_perm_codes()
RETURNS text[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $fn$
  SELECT CASE
    WHEN session_user::text <> %L THEN ARRAY[]::text[]
    ELSE COALESCE(
      (SELECT array_agg(DISTINCT btrim(x))
       FROM unnest(string_to_array(btrim(current_setting('itpm.perm_codes', true)), ',')) AS x
       WHERE btrim(x) <> ''),
      ARRAY[]::text[])
  END;
$fn$;
$ddl$, v_app_role);

  EXECUTE $ddl$
CREATE OR REPLACE FUNCTION public.itpm_can_see(p_group text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $fn$
DECLARE
  v_codes text[] := public.itpm_current_perm_codes();
BEGIN
  IF v_codes IS NULL OR cardinality(v_codes) = 0 THEN
    RETURN false;
  END IF;
  CASE p_group
    -- 成本单价/成本合计/基础利润/利润构成/含成本快照/采购与发票单价：
    -- 仅项目经理、预算员、采购员，不授予系统管理员与报价员
    WHEN 'COST'   THEN RETURN v_codes && ARRAY['PERM-0002','PERM-0004','PERM-0005'];
    -- 对外报价单价/金额/合计与合同/预算等销售侧金额
    WHEN 'QUOTE'  THEN RETURN v_codes && ARRAY['PERM-0002','PERM-0004','PERM-0005','PERM-0012'];
    -- 附加利润率：报价员可见，成本单价与基础利润率不可见
    WHEN 'ADDON'  THEN RETURN v_codes && ARRAY['PERM-0002','PERM-0004','PERM-0005','PERM-0012'];
    -- 财务发票/税务/对账金额，排除报价员
    WHEN 'FIN'    THEN RETURN v_codes && ARRAY['PERM-0002','PERM-0004','PERM-0005','PERM-0011'];
    -- 利润率上下限、红线、升级幅度与授权配置
    WHEN 'POLICY' THEN RETURN v_codes && ARRAY['PERM-0002','PERM-0004'];
    ELSE RETURN false;
  END CASE;
END;
$fn$;
REVOKE ALL ON FUNCTION public.itpm_current_perm_codes() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.itpm_can_see(text) FROM PUBLIC;
$ddl$;
  -- 视图调用的 itpm_can_see 显式授予 app/ro EXECUTE（无 GRANT OPTION；只读会话受 session_user 约束不能提权）
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.itpm_can_see(text) TO %I, %I',
                 v_app_role, v_ro_role);
END
$prov$;

-- ----------------------------------------------------------------------------
-- 2. 列级 GRANT 白名单 + public.itpm_v_<表名> 安全视图
--    敏感列映射为唯一事实来源；分组 COST / QUOTE / ADDON / FIN / POLICY。
-- ----------------------------------------------------------------------------
DO $prov$
DECLARE
  v_app_role   text := btrim(current_setting('itpm_prov.app_role', true));
  v_ro_role    text := btrim(current_setting('itpm_prov.ro_role', true));
  v_sensitive  jsonb := '{
    "sys_setting": {"setting_value":"POLICY","default_value":"POLICY","value_options":"POLICY"},
    "sys_setting_log": {"before_value":"POLICY","after_value":"POLICY","change_reason":"POLICY"},
    "sys_audit_log": {"action_desc":"COST","before_value":"COST","after_value":"COST"},
    "cost_import_log": {"recognized_value":"COST","validation_result":"COST","original_value":"COST","modified_value":"COST"},
    "pm_budget": {"total_amount":"QUOTE","tax_rate":"QUOTE","contingency_rate":"QUOTE","contingency_amount":"QUOTE"},
    "pm_budget_item": {"amount":"QUOTE","used_amount":"QUOTE"},
    "pm_install_detail_boq": {"allocated_amount":"QUOTE"},
    "pm_change": {"before_snapshot":"COST","after_snapshot":"COST","affected_boq_items":"COST","impact_amount":"COST"},
    "ds_drawing_diff": {"boq_diff":"COST","amount_diff":"COST","diff_summary":"COST"},
    "pm_project_situation": {"content_json":"COST"},
    "cost_supplier": {"rating_price":"COST","rating_total":"COST"},
    "cost_price_item": {"unit_price":"COST","price_min":"COST","price_max":"COST","price_change_note":"COST"},
    "cost_price_history": {"unit_price":"COST"},
    "cost_labor_item": {"unit_price":"COST"},
    "boq_profit_mode_setting": {"default_rate":"POLICY","default_rate_basis":"POLICY","base_rate":"POLICY","adjust_delta":"POLICY","adjust_reason":"POLICY","limit_match_snapshot":"POLICY","min_rate_initial":"POLICY","max_rate_initial":"POLICY","min_rate":"POLICY","max_rate":"POLICY","limit_adjust_amplitude":"POLICY","limit_adjust_reason":"POLICY"},
    "boq_profit_limit_default": {"default_rate_default":"POLICY","min_rate_default":"POLICY","max_rate_default":"POLICY"},
    "boq_profit_rule": {"rate_value":"POLICY"},
    "boq_profit_limit_auth": {"max_adjust_amplitude":"POLICY"},
    "boq_profit_log": {"before_rate":"POLICY","after_rate":"POLICY","before_value":"POLICY","after_value":"POLICY","reason":"POLICY"},
    "boq_profit_escalation": {"before_min_rate":"POLICY","before_max_rate":"POLICY","after_min_rate":"POLICY","after_max_rate":"POLICY","adjust_amplitude":"POLICY","auth_max_amplitude":"POLICY","exceed_amplitude":"POLICY","apply_evidence":"POLICY"},
    "boq_profit_escalation_rule": {"exceed_min_amplitude":"POLICY","exceed_max_amplitude":"POLICY","redline_min_rate":"POLICY"},
    "boq_profit_limit_log": {"before_min_rate":"POLICY","before_max_rate":"POLICY","after_min_rate":"POLICY","after_max_rate":"POLICY","adjust_amplitude":"POLICY","auth_max_amplitude":"POLICY","reason":"POLICY"},
    "boq_quotation": {
      "profit_policy_snapshot":"COST","base_profit_rate":"COST",
      "cost_total_amount":"COST","cost_material_amount":"COST","cost_equipment_amount":"COST","cost_labor_amount":"COST",
      "profit_amount":"COST","actual_profit_rate":"COST","profit_rate":"COST","management_fee_rate":"COST",
      "addon_profit_rate":"ADDON",
      "total_amount":"QUOTE","material_amount":"QUOTE","labor_amount":"QUOTE","tax_rate":"QUOTE",
      "tax_amount":"QUOTE","total_amount_with_tax":"QUOTE","measure_fee":"QUOTE","provisional_sum":"QUOTE"
    },
    "boq_quotation_item": {
      "cost_material_price":"COST","cost_labor_price":"COST","cost_unit_price":"COST","cost_amount":"COST",
      "base_profit_rate":"COST","base_profit_rate_source":"COST","profit_rate":"COST","profit_amount":"COST",
      "profit_calc_detail":"COST","price_snapshot":"COST","price_select_reason":"COST",
      "no_cost_price":"COST","cost_price_expired":"COST","is_manual_profit":"COST","manual_profit_reason":"COST",
      "addon_profit_rate":"ADDON","addon_profit_rate_source":"ADDON","addon_profit_rule_id":"ADDON",
      "material_unit_price":"QUOTE","labor_unit_price":"QUOTE","unit_price":"QUOTE",
      "material_amount":"QUOTE","labor_amount":"QUOTE","amount":"QUOTE","is_manual_price":"QUOTE"
    },
    "boq_price_snapshot": {"snapshot_unit_price":"COST"},
    "pm_contract": {"total_amount":"QUOTE","tax_rate":"QUOTE","amount_excl_tax":"QUOTE","warranty_rate":"QUOTE","warranty_amount":"QUOTE","warranty_balance":"QUOTE"},
    "pm_contract_item": {"unit_price":"QUOTE","amount":"QUOTE","qty_diff":"QUOTE","price_diff":"QUOTE","amount_diff":"QUOTE"},
    "pm_payment_plan": {"amount":"QUOTE","warranty_withheld":"QUOTE","paid_amount":"QUOTE"},
    "pm_purchase_request": {"total_amount":"COST"},
    "pm_purchase_request_item": {"budget_unit_price":"COST","budget_amount":"COST","over_budget":"COST"},
    "pm_purchase_order": {"total_amount":"COST","tax_rate":"COST"},
    "pm_purchase_order_item": {"unit_price":"COST","amount":"COST","tax_amount":"COST","qty_diff":"COST","price_diff":"COST","cost_price_diff":"COST","amount_diff":"COST","diff_rate":"COST","price_higher_reason":"COST"},
    "pm_stock_issue_item": {"unit_price":"COST","amount":"COST"},
    "pm_visa": {"unit_price":"QUOTE","amount":"QUOTE"},
    "fin_cost_ledger": {"unit_price":"COST","amount":"COST","tax_amount":"COST","cost_price_ref":"COST","cost_saving":"COST"},
    "fin_invoice": {"amount_excl_tax":"FIN","tax_rate":"FIN","tax_amount":"FIN","amount_incl_tax":"FIN"},
    "fin_invoice_item": {"unit_price":"FIN","amount_excl_tax":"FIN","tax_rate":"FIN","tax_amount":"FIN","amount_incl_tax":"FIN"},
    "fin_tax_ledger": {"output_tax":"FIN","input_tax":"FIN","deductible_input_tax":"FIN","city_tax":"FIN","surcharge_total":"FIN","income_tax":"FIN"},
    "fin_overhead_rule": {"fixed_amount":"FIN"},
    "fin_overhead_alloc": {"total_base":"FIN","alloc_amount":"FIN"},
    "fin_finance_sync": {"total_amount":"FIN","diff_amount":"FIN"},
    "fin_profit_statement": {"contract_revenue":"COST","change_revenue":"COST","visa_revenue":"COST","revenue_total":"COST","expected_revenue":"COST","material_cost":"COST","labor_cost":"COST","subcontract_cost":"COST","measure_cost":"COST","machinery_cost":"COST","cost_total":"COST","gross_profit":"COST","tax_surcharge":"COST","operating_profit":"COST","gross_margin":"COST","operating_margin":"COST","budget_gross_profit":"COST"},
    "fin_profit_forecast": {"forecast_revenue":"COST","incurred_cost":"COST","remaining_cost":"COST","forecast_cost":"COST","forecast_gross_profit":"COST","quoted_gross_profit":"COST","deviation":"COST","deviation_rate":"COST","detail":"COST"},
    "fin_four_calc": {"quote_amount":"COST","cost_amount":"COST","contract_amount":"COST","purchase_amount":"COST","actual_amount":"COST","quote_deviation":"COST","purchase_saving":"COST","gross_profit":"COST","contract_unit_price":"COST","actual_unit_price":"COST","qty_variance":"COST","price_variance":"COST","total_variance":"COST","variance_note":"COST"},
    "inv_material": {"return_fee_rate":"COST"},
    "inv_stock": {"unit_price":"COST","purchase_unit_price":"COST","tax_amount":"COST","in_amount":"COST","stock_amount":"COST"},
    "inv_stock_in_item": {"purchase_unit_price":"COST","unit_price":"COST","tax_amount":"COST","amount":"COST"},
    "inv_stock_return_item": {"unit_price":"COST","amount":"COST","cost_reversal_amount":"COST"},
    "inv_issue_fee": {"amount":"COST","tax_amount":"COST"},
    "inv_transfer_item": {"unit_price":"COST","amount":"COST"},
    "inv_return_goods": {"return_amount":"COST","fee_amount":"COST","net_amount":"COST"},
    "inv_return_goods_item": {"unit_price":"COST","return_amount":"COST","fee_amount":"COST","not_returnable_amount":"COST"},
    "inv_surplus": {"total_in_amount":"COST","total_installed_amount":"COST","total_issue_fee":"COST","total_damage_amount":"COST","total_return_goods_net":"COST","material_cost_total":"COST","surplus_amount_total":"COST","reusable_amount":"COST"},
    "inv_surplus_item": {"unit_price":"COST","surplus_amount":"COST","scrap_amount":"COST"},
    "inv_stock_ledger": {"unit_price":"COST","amount":"COST"}
  }'::jsonb;
  -- 只读账号额外禁止读取的账号/企业敏感列（加密密文与口令哈希）
  v_ro_deny    jsonb := '{
    "sys_user": ["password_hash","id_card_no"],
    "sys_company": ["bank_account","tax_no"]
  }'::jsonb;
  -- 实际迁移 SQL 中注释明确「只追加」的 10 张表
  v_append_only text[] := ARRAY[
    'sys_setting_log','sys_audit_log','pm_project_status_log','cost_import_log',
    'cost_price_history','boq_price_snapshot','boq_profit_log','boq_profit_limit_log',
    'fin_finance_sync','inv_stock_ledger'
  ];
  v_map       jsonb;
  v_ro_map    jsonb;
  v_cols_app  text;
  v_cols_ro   text;
  v_select    text;
  v_expr      text;
  r           record;
  a           record;
BEGIN
  -- 每轮先全量撤销两账号在 public 表上的表级与列级权限，再按白名单重建
  FOR r IN
    SELECT c.oid, c.relname
    FROM pg_class c
    WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
    ORDER BY c.relname
  LOOP
    EXECUTE format('REVOKE ALL ON TABLE public.%I FROM %I, %I',
                   r.relname, v_app_role, v_ro_role);
    -- Flyway 元数据表：应用与只读均零权限
    IF r.relname LIKE 'flyway%' THEN
      CONTINUE;
    END IF;

    v_map := COALESCE(v_sensitive -> (r.relname::text), '{}'::jsonb);
    v_ro_map := v_map || COALESCE(v_ro_deny -> (r.relname::text), '{}'::jsonb);

    SELECT string_agg(quote_ident(attname), ', ' ORDER BY attnum)
      INTO v_cols_app
      FROM pg_attribute
      WHERE attrelid = r.oid AND attnum > 0 AND NOT attisdropped
        AND NOT (v_map ? (attname::text));
    SELECT string_agg(quote_ident(attname), ', ' ORDER BY attnum)
      INTO v_cols_ro
      FROM pg_attribute
      WHERE attrelid = r.oid AND attnum > 0 AND NOT attisdropped
        AND NOT (v_ro_map ? (attname::text));
    IF v_cols_app IS NOT NULL THEN
      EXECUTE format('GRANT SELECT (%s) ON TABLE public.%I TO %I',
                     v_cols_app, r.relname, v_app_role);
    END IF;
    IF v_cols_ro IS NOT NULL THEN
      EXECUTE format('GRANT SELECT (%s) ON TABLE public.%I TO %I',
                     v_cols_ro, r.relname, v_ro_role);
    END IF;

    -- 列级白名单限制的是 SELECT；INSERT/UPDATE 按表授予，避免阻断业务写入敏感列
    IF r.relname = ANY(v_append_only) THEN
      EXECUTE format('GRANT INSERT ON TABLE public.%I TO %I', r.relname, v_app_role);
    ELSE
      EXECUTE format('GRANT INSERT, UPDATE ON TABLE public.%I TO %I', r.relname, v_app_role);
    END IF;
  END LOOP;

  -- 序列仅授权应用账号；备份经 pg_read_all_data 获得读取权
  EXECUTE format('REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC, %I, %I',
                 v_app_role, v_ro_role);
  EXECUTE format('GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO %I', v_app_role);

  -- 为含敏感列的表生成 public.itpm_v_<表名> 安全视图（owner 为执行本脚本的 DBA）
  FOR r IN
    SELECT c.oid, c.relname
    FROM pg_class c
    WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
    ORDER BY c.relname
  LOOP
    v_map := COALESCE(v_sensitive -> (r.relname::text), '{}'::jsonb);
    IF v_map = '{}'::jsonb THEN
      CONTINUE;
    END IF;
    v_select := '';
    FOR a IN
      SELECT attname
      FROM pg_attribute
      WHERE attrelid = r.oid AND attnum > 0 AND NOT attisdropped
      ORDER BY attnum
    LOOP
      IF v_map ? (a.attname::text) THEN
        v_expr := format('CASE WHEN public.itpm_can_see(%L) THEN %I ELSE NULL END',
                         v_map ->> (a.attname::text), a.attname);
      ELSE
        v_expr := quote_ident(a.attname);
      END IF;
      v_select := v_select
                  || CASE WHEN v_select = '' THEN '' ELSE ', ' END
                  || v_expr || ' AS ' || quote_ident(a.attname);
    END LOOP;
    EXECUTE format('CREATE OR REPLACE VIEW public.%I AS SELECT %s FROM public.%I',
                   'itpm_v_' || r.relname, v_select, r.relname);
    -- 仅逐视图授权，绝不 GRANT ... ON ALL TABLES IN SCHEMA public
    EXECUTE format('GRANT SELECT ON TABLE public.%I TO %I, %I',
                   'itpm_v_' || r.relname, v_app_role, v_ro_role);
  END LOOP;
END
$prov$;

COMMIT;
