-- ============================================================================
-- IT 项目管理系统　基线校验脚本（纯 PostgreSQL 16 SQL）
-- 用法：psql -v ON_ERROR_STOP=1 -d <db_name> -f db/verify-baseline.sql
-- 口径：仅统计 public 下业务表；不计 Flyway 历史表、约束隐式索引、视图与物化视图。
-- ============================================================================

DO $$
DECLARE
    v_tables           bigint;
    v_columns          bigint;
    v_explicit_indexes bigint;
    v_foreign_keys     bigint;
    v_check_constraints bigint;

    v_menu             bigint;
    v_menu_l1          bigint;
    v_menu_l2          bigint;
    v_menu_l3          bigint;
    v_menu_orphan      bigint;
    v_menu_bad_level   bigint;
    v_menu_bad_parent  bigint;
    v_menu_link        bigint;
    v_menu_link_orphan bigint;

    v_permission       bigint;
    v_unit             bigint;
    v_dict_type        bigint;

    v_alert_rule       bigint;
    v_alert_enabled    bigint;
    v_alert_inventory  bigint;
    v_alert_profit     bigint;
    v_alert_remark     bigint;

    v_limit_auth       bigint;
    v_limit_default    bigint;
    v_escalation_rule  bigint;
    v_escalation_enabled bigint;
    v_escalation_l1    bigint;
    v_setting          bigint;
    r                  record;
BEGIN
    -- 业务表（排除 Flyway 历史表；relkind = 'r' 排除视图与物化视图）
    SELECT count(*) INTO v_tables
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind = 'r'
      AND c.relname <> 'flyway_schema_history';

    -- 业务表字段数（排除系统列与已删除列）
    SELECT count(*) INTO v_columns
    FROM pg_catalog.pg_attribute a
    JOIN pg_catalog.pg_class c ON c.oid = a.attrelid
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind = 'r'
      AND c.relname <> 'flyway_schema_history'
      AND a.attnum > 0
      AND NOT a.attisdropped;

    -- 显式索引：排除主键 / 唯一 / 排除约束自动创建的隐式索引（pg_constraint.conindid）
    SELECT count(*) INTO v_explicit_indexes
    FROM pg_catalog.pg_class ic
    JOIN pg_catalog.pg_namespace n ON n.oid = ic.relnamespace
    JOIN pg_catalog.pg_index i ON i.indexrelid = ic.oid
    JOIN pg_catalog.pg_class tc ON tc.oid = i.indrelid
    WHERE n.nspname = 'public'
      AND ic.relkind = 'i'
      AND tc.relkind = 'r'
      AND tc.relname <> 'flyway_schema_history'
      AND NOT EXISTS (
          SELECT 1 FROM pg_catalog.pg_constraint con
          WHERE con.conindid = ic.oid AND con.contype IN ('p', 'u', 'x')
      );

    SELECT count(*) INTO v_foreign_keys
    FROM pg_catalog.pg_constraint con
    WHERE con.connamespace = 'public'::regnamespace
      AND con.contype = 'f';

    SELECT count(*) INTO v_check_constraints
    FROM pg_catalog.pg_constraint con
    WHERE con.connamespace = 'public'::regnamespace
      AND con.contype = 'c';

    -- 菜单及其层级分布
    SELECT count(*),
           count(*) FILTER (WHERE menu_no BETWEEN 1 AND 9),
           count(*) FILTER (WHERE menu_no BETWEEN 100 AND 999),
           count(*) FILTER (WHERE menu_no BETWEEN 10000 AND 99999),
           count(*) FILTER (WHERE parent_no = 0),
           count(*) FILTER (WHERE parent_no <> menu_no / 100),
           count(*) FILTER (WHERE parent_no <> 0
                              AND NOT EXISTS (SELECT 1 FROM sys_menu p WHERE p.menu_no = m.parent_no))
    INTO v_menu, v_menu_l1, v_menu_l2, v_menu_l3, v_menu_orphan, v_menu_bad_level, v_menu_bad_parent
    FROM sys_menu m;

    -- 菜单与权限关联（PERM-0001 授予全部菜单）
    SELECT count(*)
    INTO v_menu_link
    FROM sys_permission_menu spm
    JOIN sys_permission p ON p.id = spm.permission_id
    WHERE p.perm_code = 'PERM-0001';

    SELECT count(*)
    INTO v_menu_link_orphan
    FROM sys_permission_menu spm
    WHERE NOT EXISTS (SELECT 1 FROM sys_permission p WHERE p.id = spm.permission_id)
       OR NOT EXISTS (SELECT 1 FROM sys_menu m WHERE m.id = spm.menu_id);

    SELECT count(*) INTO v_permission FROM sys_permission;
    SELECT count(*) INTO v_unit       FROM sys_unit;
    SELECT count(*) INTO v_dict_type  FROM sys_dict_type;

    -- 预警规则：总数、启用状态、库存 14 条、利润率 4 条、错位说明修复
    SELECT count(*),
           count(*) FILTER (WHERE is_enabled = TRUE),
           count(*) FILTER (WHERE alert_code IN (
               'STOCK_NEGATIVE','OVER_ISSUE_UNAPPROVED','ISSUE_NOT_INSTALLED','RETURN_NOT_HANDLED',
               'DAMAGE_NO_RESPONSIBLE','ISSUE_FEE_NOT_ALLOC','SURPLUS_NOT_ANALYZED','SURPLUS_NOT_DISPOSED',
               'RETURN_GOODS_OVERDUE','RG_FEE_NO_INVOICE_ITEM','MEASURE_NOT_RECORDED','CONV_RULE_MISSING',
               'CONV_ODD_NOT_HANDLED','CONV_AMOUNT_DIFF')),
           count(*) FILTER (WHERE alert_code IN (
               'PROFIT_ESCALATION_TIMEOUT','PROFIT_LIMIT_UNAUTHORIZED',
               'PROFIT_LIMIT_TIER_MISSING','PROFIT_RATE_BELOW_REDLINE')),
           count(*) FILTER (WHERE remark IS NOT NULL)
    INTO v_alert_rule, v_alert_enabled, v_alert_inventory, v_alert_profit, v_alert_remark
    FROM sys_alert_rule;

    SELECT count(*) INTO v_limit_auth      FROM boq_profit_limit_auth;
    SELECT count(*) INTO v_limit_default   FROM boq_profit_limit_default;
    SELECT count(*),
           count(*) FILTER (WHERE is_enabled),
           count(*) FILTER (WHERE is_enabled = TRUE AND escalation_level = 1 AND is_final_level = TRUE
                              AND rule_code = 'ESC-RULE-L1')
    INTO v_escalation_rule, v_escalation_enabled, v_escalation_l1
    FROM boq_profit_escalation_rule;
    SELECT count(*) INTO v_setting         FROM sys_setting;

    FOR r IN
        SELECT * FROM (VALUES
            ('业务表数',                      v_tables,             119::bigint),
            ('业务表字段数',                  v_columns,            2388::bigint),
            ('显式索引数',                    v_explicit_indexes,   296::bigint),
            ('外键数',                        v_foreign_keys,       290::bigint),
            ('CHECK 约束数',                  v_check_constraints,  169::bigint),
            ('菜单 sys_menu',                 v_menu,               137::bigint),
            ('菜单一级',                      v_menu_l1,            8::bigint),
            ('菜单二级',                      v_menu_l2,            43::bigint),
            ('菜单三级',                      v_menu_l3,            86::bigint),
            ('菜单一级父级占位',              v_menu_orphan,        8::bigint),
            ('菜单层级编码异常',              v_menu_bad_level,     0::bigint),
            ('菜单父级缺失',                  v_menu_bad_parent,    0::bigint),
            ('菜单-权限关联（PERM-0001）',    v_menu_link,          137::bigint),
            ('菜单-权限关联孤立行',           v_menu_link_orphan,   0::bigint),
            ('权限 sys_permission',           v_permission,         13::bigint),
            ('计量单位 sys_unit',             v_unit,               26::bigint),
            ('字典类型 sys_dict_type',        v_dict_type,          22::bigint),
            ('预警规则 sys_alert_rule',       v_alert_rule,         56::bigint),
            ('预警规则启用数',                v_alert_enabled,      56::bigint),
            ('库存与单位换算类预警',          v_alert_inventory,    14::bigint),
            ('利润率类预警',                  v_alert_profit,       4::bigint),
            ('预警规则说明写入 remark',       v_alert_remark,       17::bigint),
            ('上下限调整授权',                v_limit_auth,         3::bigint),
            ('上下限分档默认值',              v_limit_default,      38::bigint),
            ('升级路径规则',                  v_escalation_rule,    3::bigint),
            ('已启用升级路径数量',            v_escalation_enabled, 1::bigint),
            ('仅 L1 启用升级路径规则',        v_escalation_l1,      1::bigint),
            ('系统设置 sys_setting',          v_setting,            10::bigint)
        ) AS t(label, actual, expected)
    LOOP
        IF r.actual IS DISTINCT FROM r.expected THEN
            RAISE EXCEPTION '基线断言失败 [%]: 期望 %, 实际 %', r.label, r.expected, r.actual;
        END IF;
        RAISE NOTICE '基线断言通过 [%]: %', r.label, r.actual;
    END LOOP;

    RAISE NOTICE '基线校验全部通过';
END $$;
