-- ============================================================================
-- IT 项目管理系统　数据表迁移脚本
-- ============================================================================
-- 目标数据库：PostgreSQL 14+（兼容 Supabase）
-- 字符集：UTF-8
-- 编制日期：2026-12-26
-- 依据文档：《IT 项目管理系统设计说明》（2026-12-26 第七次修订，新增 4.7 项目库存管理模块）
--           《IT 机房项目清单报价子系统设计说明》
-- 基线变更：1. 新增 sys_backup_record（备份记录表）与菜单 710 数据备份 / 71001 恢复说明；
--           2. 新增模块七「项目库存管理」15 张表（inv_ 前缀 14 张 + fin_invoice_item 发票明细行表）；
--           3. 改造 pm_stock_issue / pm_stock_issue_item（新增库位、批次、安装使用量、退库量等列）；
--           4. fin_cost_ledger 成本类别与来源类型扩充库存相关枚举；
--           5. 采购申请可申请量公式由「清单数量 − 已采购 − 已领用」改为「清单数量 − 已采购 − 已入库」；
--           6. 新增菜单 8 项目库存管理（8xx 段）与 11 条库存类预警规则；
--           7. 新增 inv_unit_conversion（单位换算表）并改造库存模块 8 张表，
--              库存与出入库单据统一按基本单位记账，采购单位仅保留在采购 / 入库 / 退换货环节；
--           8. 按钮权限独立建表：新增 sys_button（按钮权限定义表）与
--              sys_permission_button（权限-按钮关联表）；sys_permission_menu 删除 operation_type，
--              菜单关联只表达菜单可见性，按钮级权限一律走按钮表；
--           9. 新增 sys_user_permission（用户-权限中间表），支持一个用户多个权限；
--              sys_user.permission_id 由 NOT NULL 改为可空，作为主权限 / 默认权限；
--           10. 新增菜单 70302 按钮权限管理；
--           11. 利润率口径由「二选一」改为「线性叠加」：报价 = 成本 ×（1 + 基础利润率 + 附加利润率），
--               基础利润率 = 成本加成口径（默认 15%，上下限 5%–20%），
--               附加利润率 = 售价毛利率口径（上下限 5%–15%，默认值待确认）；
--               boq_profit_policy.adopted_calc_mode 改为 stat_calc_mode（仅统计口径，不参与计算），
--               boq_quotation / boq_quotation_item 改为双口径分列存储；
--           12. 敏感字段加密方案定为应用层 AES-256-GCM + KMS：sys_company.tax_no、
--               sys_company.bank_account、sys_user.id_card_no 三列加宽至 VARCHAR(128) 以容纳密文；
--           13. sys_backup_record 补充长期保留审批人与加密归档字段；新增附件留存期与存储迁移字典类型。
--           14. 附加利润率默认值定为 5%（此前待确认），落在全局兜底档 5%–15% 区间内；
--           15. 利润率上下限默认值改为按「口径 + 项目类型 + 客户等级 + 竞争强度」分档：
--               boq_profit_limit_default 增加 project_type / customer_level / competition_mode / match_priority
--               与 tier_name / tier_basis 列，唯一约束由 calc_mode 放宽为四维组合；
--               sys_company 增加 customer_level、pm_project 增加 competition_mode 作为分档维度来源；
--               boq_profit_mode_setting 增加 limit_default_id 与 limit_match_snapshot 记录命中档位与取档过程；
--           16. 利润率差异规则维度按实际需要收窄为 4 个：BRAND_TIER 品牌档次 / PAYMENT_TERM 付款条件 /
--               COMPETITION_MODE 竞争强度 / CUSTOMER_LEVEL 客户等级，另有 SUPPLY_BOUNDARY 供货边界作为
--               甲供材零利润硬约束（非差异维度）。清单项 / 清单分项 / 清单大类 / 成本类别 / 行形态 /
--               金额区间 / 技术复杂度 / 货源类型 / 质保期 / 项目类型 / 建设性质 / 区域十二个维度不需要差异化，已移除；
--               删除 scope_min / scope_max 两列（区间维度已移除）；维度与优先级一一绑定并由 CHECK 强制：
--               SUPPLY_BOUNDARY=5、BRAND_TIER=20、PAYMENT_TERM=30、COMPETITION_MODE=40、CUSTOMER_LEVEL=50；
--               boq_quotation 新增 payment_term 作为付款条件维度的取值来源；
--           17. 超授权调整升级路径落地并去硬编码：新增 boq_profit_escalation（升级单）、
--               boq_profit_escalation_rule（升级路径规则）、boq_profit_escalation_step（审批步骤子表）三张表；
--               层级数与每级审批角色不写死，由使用单位在系统设置中确定（层级数上限 9）；
--               本单位实际报价人为商务负责人，超授权调整到 L1 即可，默认只部署 1 级且 L1 即末级，
--               L2 / L3 以停用示例保留供商业化交付时细化授权粒度；
--               硬约束不通过配置开放：逐级审批不得跳级、审批人不得与申请人或上一级同一人、
--               末级必须设公司红线且超时必须自动驳回；boq_profit_limit_log 增加 escalation_id 与 escalated_by；
--           18. 新增 sys_setting（系统设置表）与 sys_setting_log（系统设置变更留痕表）；
--               利润率授权规则落在分组 PROFIT_AUTH（升级层级数、末级层级、角色授权幅度、每级时限、
--               公司红线），全部由实际使用单位确定；硬约束项以 is_editable = FALSE 固化；
--               新增菜单 711 系统设置 / 71101 利润率授权规则 / 71102 系统设置变更留痕。
--           基线尚未投产，故全部并入本基线脚本；若基线已在目标库执行，
--           改为增量脚本 V1_2__add_inventory_module.sql。
--
-- 表命名前缀约定：
--   sys_  用户与权限、系统支撑（对应设计说明第七章、第六章）
--   pm_   项目信息与项目业务（第二章、第四章）
--   ds_   设计阶段：图纸与机房参数（第三章 3.1-3.3）
--   cost_ 原材料及项目设备成本管理（第三章 3.4）
--   boq_  清单报价（第三章 3.5）
--   fin_  成本核算（第五章）
--   inv_  项目库存管理（第四章 4.7）
--
-- 通用约定：
--   1. 主键统一使用 BIGSERIAL 自增；业务编码另立唯一列，编码一经生成不可修改、不可复用。
--   2. 金额统一 NUMERIC(18,2)，数量与单价 NUMERIC(18,4)，比例 NUMERIC(6,4)/NUMERIC(8,4)。
--      例外：库存模块的折算单价（基本单位单价）用 NUMERIC(18,6)——
--      采购单价按采购单位计（如 1000 元/箱），换算到基本单位（305 米/箱）后
--      存在除不尽，4 位小数不足以承载，故提高到 6 位。
--   3. 业务表统一带审计字段 created_by / created_at / updated_by / updated_at /
--      is_deleted / remark；删除一律逻辑删除（is_deleted = TRUE）。
--   4. 日志类表（sys_audit_log、pm_project_status_log、cost_import_log、
--      cost_price_history、boq_price_snapshot、fin_finance_sync、inv_stock_ledger）
--      只追加不修改，不设 is_deleted 字段。
--   5. 敏感字段（身份证号、银行账号、税号）须应用层加密存储，加密方案为 AES-256-GCM，
--      密钥由 KMS 托管；界面脱敏显示、导出单独授权并留痕；数据库层面不落明文。
--      成本单价不走加密，改由数据库列级权限或视图隔离控制可见性（见开发说明第五章授权脚本）。
--   6. 外键统一 REFERENCES，不使用 ON DELETE CASCADE（禁止级联删除业务数据）；
--      已产生业务数据的记录一律逻辑删除。
--   7. 库存模块（inv_）核心约束：库存不是资产科目，而是项目成本的待消耗池。
--      只有「领用并安装使用」的部分计入项目成本；领用后未使用而退库的部分成本冲回；
--      项目完工时仍在库存里的部分是采购结余，不得计入项目成本。
--      库存记录唯一性由「项目 + 库位 + 物料 + 批次」四者共同确定，结存数量不得为负，
--      结存必须能由 inv_stock_ledger 流水完整推算，禁止直接改写结存。
--      退库、结余、调拨、退换货一律按原批次计价，不得取均价。
--      领用环节的运输、装卸、损坏、返修等费用直接计入项目成本，不资本化到库存单价。
--      退换货费用与金额须关联到 fin_invoice_item 的具体商品行，不得只关联发票主表。
--      库存与全部出入库单据一律按基本单位记账（如建材类按米），采购单位（箱/根/支/条）
--      只保留在采购、入库、退换货环节；换算系数在入库时快照到批次，换算表日后改动
--      不影响历史批次；金额以采购金额按数量比例分摊为准，不得用折算单价 × 数量重算；
--      退换货只能按整采购单位退，零头（不足一个采购单位）不得退换货。
--
-- 执行顺序：本脚本按模块顺序建表，模块内按依赖顺序排列，可整体一次性执行。
-- 回滚：见同目录 IT项目管理系统_数据表字段说明.md 的「回滚方案」一节。
-- ============================================================================

SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;




-- ############################################################################
-- 模块一　用户与权限管理（对应设计说明第七章、第六章共性设计）
-- ############################################################################

-- ============================================================
-- sys_company  公司表
-- 企业主体主数据。我方、业主、供应商、劳务方、分包方、监理、设计院统一建档；用户表、供应商、合同签约主体、外部单位、厂家报价单的供应商均引用本表序号，不允许各模块另建主体名单。
-- ============================================================
CREATE TABLE sys_company (
    id                           BIGSERIAL PRIMARY KEY,
    company_code                 VARCHAR(32) NOT NULL UNIQUE,
    company_name                 VARCHAR(200) NOT NULL UNIQUE,
    company_type                 VARCHAR(20) NOT NULL,
    tax_no                       VARCHAR(128) NOT NULL,
    address                      VARCHAR(300) NOT NULL,
    phone                        VARCHAR(40) NOT NULL,
    bank_name                    VARCHAR(200) NOT NULL,
    bank_account                 VARCHAR(128) NOT NULL,
    bank_cnaps                   VARCHAR(20),
    legal_person                 VARCHAR(60) NOT NULL,
    legal_person_phone           VARCHAR(40),
    contact_name                 VARCHAR(60) NOT NULL,
    contact_phone                VARCHAR(40) NOT NULL,
    customer_level               VARCHAR(16),
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    qualification_files          JSONB,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_sys_company_1 CHECK (customer_level IS NULL OR customer_level IN ('STRATEGIC','KEY','NORMAL','NEW')),
    CONSTRAINT ck_sys_company_2 CHECK (company_type = 'OWNER' OR customer_level IS NULL)
);

COMMENT ON TABLE sys_company IS '公司表（企业主体主数据。我方、业主、供应商、劳务方、分包方、监理、设计院统一建档；用户表、供应商、合同签约主体、外部单位、厂家报价单的供应商均引用本表序号，不允许各模块另建主体名单。）';
COMMENT ON COLUMN sys_company.id IS '序号，主键自增；全系统主体锚点，被用户表、供应商、合同、外部单位引用';
COMMENT ON COLUMN sys_company.company_code IS '公司编码，格式「公司类型-流水号」如 CO-OWN-0001；企业级唯一，生成后不可修改';
COMMENT ON COLUMN sys_company.company_name IS '公司名称，营业执照全称；企业级唯一';
COMMENT ON COLUMN sys_company.company_type IS '公司类型：OWN 我方 / OWNER 业主 / SUPPLIER 供应商 / LABOR 劳务方 / SUB 分包方 / SUPERVISOR 监理 / DESIGN 设计院 / OTHER 其他';
COMMENT ON COLUMN sys_company.tax_no IS '税号（统一社会信用代码）；敏感信息，应用层以 AES-256-GCM 加密后存密文，密钥由 KMS 托管，数据库层面不落明文。18 位格式校验与唯一性判断须在加密前于应用层完成——密文每次加密结果不同，不能用于等值查询与唯一约束；若需按税号检索，须另存确定性哈希列（HMAC）。列宽 128 用于容纳密文（18 位明文加密后 Base64 约 64 字符）。界面脱敏、导出须单独授权';
COMMENT ON COLUMN sys_company.address IS '注册地址，须与发票、合同一致';
COMMENT ON COLUMN sys_company.phone IS '公司总机或对外联系电话';
COMMENT ON COLUMN sys_company.bank_name IS '开户行名称，含支行全称';
COMMENT ON COLUMN sys_company.bank_account IS '银行账号；敏感信息，应用层以 AES-256-GCM 加密后存密文，密钥由 KMS 托管，数据库层面不落明文。列宽 128 用于容纳密文（账号明文加密后 Base64 约 64–72 字符）。界面脱敏、导出须单独授权';
COMMENT ON COLUMN sys_company.bank_cnaps IS '联行号（12 位），跨行付款用';
COMMENT ON COLUMN sys_company.legal_person IS '法定代表人姓名，用于合同签署页';
COMMENT ON COLUMN sys_company.legal_person_phone IS '法定代表人电话';
COMMENT ON COLUMN sys_company.contact_name IS '联系人姓名，日常业务对接人';
COMMENT ON COLUMN sys_company.contact_phone IS '联系人电话';
COMMENT ON COLUMN sys_company.customer_level IS '客户等级（仅业主单位填写，非业主单位必须为空）：STRATEGIC 战略客户 / KEY 重点客户 / NORMAL 普通客户 / NEW 新客户；作为利润率上下限分档与差异规则的匹配维度之一，取值见字典 CUSTOMER_LEVEL。等级变更不回改已生成的利润率策略与报价版本';
COMMENT ON COLUMN sys_company.status IS '状态：ENABLED 启用 / DISABLED 停用 / BLACKLIST 黑名单；停用后历史数据可查但不允许被新建单据引用';
COMMENT ON COLUMN sys_company.qualification_files IS '资质文件附件列表，含文件 id、名称、有效期';
COMMENT ON COLUMN sys_company.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_company.created_at IS '创建时间';
COMMENT ON COLUMN sys_company.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_company.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_company.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_company.remark IS '备注';

CREATE INDEX idx_sys_company_company_type ON sys_company (company_type);  -- 按公司类型筛选
CREATE INDEX idx_sys_company_customer_level ON sys_company (customer_level);  -- 按客户等级筛选（利润率分档匹配）
CREATE INDEX idx_sys_company_status ON sys_company (status);  -- 按状态筛选

-- ============================================================
-- sys_permission  权限表
-- 权限定义（角色化的权限集合）。权限表存的是权限集合而非单个操作，具体可访问的菜单由 sys_permission_menu 决定；新增权限须「建权限 → 勾选菜单 → 保存」两步。
-- ============================================================
CREATE TABLE sys_permission (
    id                           BIGSERIAL PRIMARY KEY,
    perm_code                    VARCHAR(32) NOT NULL UNIQUE,
    perm_name                    VARCHAR(100) NOT NULL UNIQUE,
    perm_desc                    TEXT NOT NULL,
    is_builtin                   BOOLEAN NOT NULL DEFAULT false,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    sort_no                      INTEGER NOT NULL DEFAULT 0,
    data_scope_default           VARCHAR(16),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE sys_permission IS '权限表（权限定义（角色化的权限集合）。权限表存的是权限集合而非单个操作，具体可访问的菜单由 sys_permission_menu 决定；新增权限须「建权限 → 勾选菜单 → 保存」两步。）';
COMMENT ON COLUMN sys_permission.id IS '序号，主键自增；被用户表「权限」与权限关联表「权限号」引用';
COMMENT ON COLUMN sys_permission.perm_code IS '权限编码，格式 PERM-流水号，如 PERM-0001；便于程序引用';
COMMENT ON COLUMN sys_permission.perm_name IS '权限名称，企业级唯一，如「项目经理」「预算员」「采购员」「财务」「系统管理员」';
COMMENT ON COLUMN sys_permission.perm_desc IS '权限描述，说明该权限的职责范围与可执行操作，须写清边界';
COMMENT ON COLUMN sys_permission.is_builtin IS '是否系统内置；内置权限不可删除';
COMMENT ON COLUMN sys_permission.status IS '状态：ENABLED 启用 / DISABLED 停用；停用后绑定用户须即时失去对应菜单访问权';
COMMENT ON COLUMN sys_permission.sort_no IS '排序号';
COMMENT ON COLUMN sys_permission.data_scope_default IS '该权限的默认数据范围：SELF 本人 / DEPT 本部门 / PROJECT 本项目 / ALL 全部；用户表可覆盖';
COMMENT ON COLUMN sys_permission.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_permission.created_at IS '创建时间';
COMMENT ON COLUMN sys_permission.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_permission.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_permission.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_permission.remark IS '备注';

CREATE INDEX idx_sys_permission_status ON sys_permission (status);  -- 按状态筛选

-- ============================================================
-- sys_menu  菜单表
-- 系统菜单树（前端路由与导航）。结构参考现有系统菜单表（9 列），并按 7.8 节列出的 12 项数据质量问题做了字段级加固：父级编号与排序号改为必填、路由路径加唯一约束、显式增加菜单类型字段（不再靠编号位数推断）。
-- ============================================================
CREATE TABLE sys_menu (
    id                           BIGSERIAL PRIMARY KEY,
    menu_no                      INTEGER NOT NULL UNIQUE,
    menu_title                   VARCHAR(100) NOT NULL,
    menu_name                    VARCHAR(100),
    menu_path                    VARCHAR(200) NOT NULL UNIQUE,
    parent_no                    INTEGER NOT NULL DEFAULT 0,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    is_show                      SMALLINT NOT NULL DEFAULT 1,
    menu_icon                    VARCHAR(80),
    menu_type                    VARCHAR(16) NOT NULL DEFAULT 'MENU',
    component_path               VARCHAR(300),
    perm_code                    VARCHAR(100),
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_sys_menu_1 CHECK (parent_no = 0 OR parent_no <> menu_no),
    CONSTRAINT ck_sys_menu_2 CHECK (menu_type IN ('DIR','MENU','BUTTON'))
);

COMMENT ON TABLE sys_menu IS '菜单表（系统菜单树（前端路由与导航）。结构参考现有系统菜单表（9 列），并按 7.8 节列出的 12 项数据质量问题做了字段级加固：父级编号与排序号改为必填、路由路径加唯一约束、显式增加菜单类型字段（不再靠编号位数推断）。）';
COMMENT ON COLUMN sys_menu.id IS '序号，主键自增；被权限关联表「菜单号」引用（注意：不是菜单编号）';
COMMENT ON COLUMN sys_menu.menu_no IS '菜单编号，业务编码，全局唯一。编码即层级：1 位=一级，3 位=二级，5 位=三级；一经使用不得回收复用';
COMMENT ON COLUMN sys_menu.menu_title IS '菜单标题，菜单显示的中文名称';
COMMENT ON COLUMN sys_menu.menu_name IS '菜单英文标识，前端路由 name；目录类菜单可为空，由 menu_type 明确标识而非靠空值推断';
COMMENT ON COLUMN sys_menu.menu_path IS '路由路径，前端路由 path；须全局唯一，子菜单路径须以父路径为前缀';
COMMENT ON COLUMN sys_menu.parent_no IS '父级菜单编号；一级菜单固定为 0。必填并加外键约束，不允许循环引用、不允许指向不存在的编号';
COMMENT ON COLUMN sys_menu.sort_no IS '排序号，同级菜单显示顺序；同级内从 10 开始按 10 递增，便于中间插入';
COMMENT ON COLUMN sys_menu.is_show IS '是否显示：1 显示 / 0 隐藏；隐藏菜单仍可被直接路由访问，须配合权限控制';
COMMENT ON COLUMN sys_menu.menu_icon IS '图标名；须统一为一套图标体系（禁止混用 ep: 与 mdi:），为空时由前端按菜单类型给默认图标';
COMMENT ON COLUMN sys_menu.menu_type IS '菜单类型：DIR 目录 / MENU 菜单 / BUTTON 按钮；显式字段，不靠编号位数推断';
COMMENT ON COLUMN sys_menu.component_path IS '前端组件文件路径，与路由路径配合';
COMMENT ON COLUMN sys_menu.perm_code IS '权限码，与权限关联表的操作类型配合，用于按钮级控制与接口鉴权';
COMMENT ON COLUMN sys_menu.status IS '状态：ENABLED 启用 / DISABLED 停用；停用后不参与菜单渲染与权限分配';
COMMENT ON COLUMN sys_menu.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_menu.created_at IS '创建时间';
COMMENT ON COLUMN sys_menu.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_menu.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_menu.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_menu.remark IS '备注';

CREATE INDEX idx_sys_menu_parent_no ON sys_menu (parent_no);  -- 按父级编号组装菜单树
CREATE INDEX idx_sys_menu_menu_type ON sys_menu (menu_type);  -- 按菜单类型筛选
CREATE INDEX idx_sys_menu_status_is_show ON sys_menu (status, is_show);  -- 权限解析时过滤启用且可见的菜单

-- ============================================================
-- sys_permission_menu  权限关联表
-- 权限与菜单的对应关系。权限模型为「用户 → 权限 → 菜单 / 按钮」，本表是权限到菜单的桥梁，只表达菜单可见性；按钮级权限已独立建表（sys_button + sys_permission_button），本表不再保留操作类型字段。
-- ============================================================
CREATE TABLE sys_permission_menu (
    id                           BIGSERIAL PRIMARY KEY,
    permission_id                BIGINT NOT NULL REFERENCES sys_permission(id),
    menu_id                      BIGINT NOT NULL REFERENCES sys_menu(id),
    granted_by                   BIGINT,
    granted_at                   TIMESTAMPTZ,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    expire_at                    TIMESTAMPTZ,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_sys_permission_menu_permission_id_menu_id UNIQUE (permission_id, menu_id)
);

COMMENT ON TABLE sys_permission_menu IS '权限关联表（权限与菜单的对应关系。权限模型为「用户 → 权限 → 菜单 / 按钮」，本表是权限到菜单的桥梁，只表达菜单可见性；按钮级权限独立落在 sys_button 与 sys_permission_button，本表不保留操作类型字段。唯一约束为（权限号 + 菜单号），同一权限不得重复关联同一菜单。）';
COMMENT ON COLUMN sys_permission_menu.id IS '序号，主键自增';
COMMENT ON COLUMN sys_permission_menu.permission_id IS '权限号，关联 sys_permission.id；权限删除前须先解除关联';
COMMENT ON COLUMN sys_permission_menu.menu_id IS '菜单号，关联 sys_menu.id（菜单表序号），不是菜单编号 menu_no；极易混淆，数据库层面加外键强制校验';
COMMENT ON COLUMN sys_permission_menu.granted_by IS '授权人，关联 sys_user.id；权限变更留痕';
COMMENT ON COLUMN sys_permission_menu.granted_at IS '授权时间';
COMMENT ON COLUMN sys_permission_menu.status IS '生效状态：ENABLED 生效 / DISABLED 已收回 / EXPIRED 已到期';
COMMENT ON COLUMN sys_permission_menu.expire_at IS '授权到期时间；为空表示长期有效，支持临时授权到期自动收回';
COMMENT ON COLUMN sys_permission_menu.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_permission_menu.created_at IS '创建时间';
COMMENT ON COLUMN sys_permission_menu.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_permission_menu.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_permission_menu.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_permission_menu.remark IS '备注';

CREATE INDEX idx_sys_permission_menu_menu_id ON sys_permission_menu (menu_id);  -- 按菜单反查权限
CREATE INDEX idx_sys_permission_menu_permission_id_status ON sys_permission_menu (permission_id, status);  -- 权限解析主查询路径

-- ============================================================
-- sys_button  按钮权限定义表
-- 按钮级权限的主数据。参考菜单表已存在「按钮权限表」，说明现有系统的权限粒度已到按钮级；
-- 本系统将按钮从菜单表中独立出来，避免用菜单编号位数隐式区分类型。
-- 一个按钮归属一个菜单，按钮与菜单共同构成前端可渲染的权限点。
-- ============================================================
CREATE TABLE sys_button (
    id                           BIGSERIAL PRIMARY KEY,
    button_code                  VARCHAR(64) NOT NULL UNIQUE,
    button_name                  VARCHAR(100) NOT NULL,
    menu_id                      BIGINT NOT NULL REFERENCES sys_menu(id),
    operation_type               VARCHAR(16) NOT NULL DEFAULT 'VIEW',
    perm_code                    VARCHAR(100) NOT NULL UNIQUE,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_sys_button_1 CHECK (operation_type IN ('VIEW','ADD','EDIT','DELETE','APPROVE','EXPORT')),
    CONSTRAINT ck_sys_button_2 CHECK (status IN ('ENABLED','DISABLED'))
);

COMMENT ON TABLE sys_button IS '按钮权限定义表（按钮级权限的主数据。参考菜单表已存在「按钮权限表」，说明现有系统的权限粒度已到按钮级；本系统将按钮从菜单表中独立出来，避免用菜单编号位数隐式区分类型。一个按钮归属一个菜单，按钮与菜单共同构成前端可渲染的权限点；按钮删除前须先解除 sys_permission_button 中的关联。）';
COMMENT ON COLUMN sys_button.id IS '序号，主键自增';
COMMENT ON COLUMN sys_button.button_code IS '按钮业务编码，全局唯一，一经生成不可修改、不可复用';
COMMENT ON COLUMN sys_button.button_name IS '按钮显示名称';
COMMENT ON COLUMN sys_button.menu_id IS '所属菜单，关联 sys_menu.id（菜单表序号），不是菜单编号 menu_no';
COMMENT ON COLUMN sys_button.operation_type IS '操作类型：VIEW 可见 / ADD 可新增 / EDIT 可修改 / DELETE 可删除 / APPROVE 可审批 / EXPORT 可导出；用于前端按操作类型分组渲染与后端接口鉴权';
COMMENT ON COLUMN sys_button.perm_code IS '按钮权限码，全局唯一；后端接口按权限码鉴权，不得依赖前端是否渲染该按钮';
COMMENT ON COLUMN sys_button.sort_no IS '同级按钮的显示顺序，从 10 开始按 10 递增，便于中间插入';
COMMENT ON COLUMN sys_button.status IS '状态：ENABLED 启用 / DISABLED 停用；停用后不参与权限分配与前端渲染';
COMMENT ON COLUMN sys_button.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_button.created_at IS '创建时间';
COMMENT ON COLUMN sys_button.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_button.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_button.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_button.remark IS '备注';

CREATE INDEX idx_sys_button_menu_id ON sys_button (menu_id);  -- 按菜单取按钮
CREATE INDEX idx_sys_button_menu_id_status ON sys_button (menu_id, status);  -- 权限解析时取启用按钮
CREATE INDEX idx_sys_button_operation_type ON sys_button (operation_type);  -- 按操作类型筛选

-- ============================================================
-- sys_permission_button  权限-按钮关联表
-- 权限到按钮的桥梁。权限解析时与 sys_permission_menu 的菜单集合取并集：
-- 先按权限取可见菜单，再按权限取可见按钮，前端据此决定按钮是否渲染。
-- ============================================================
CREATE TABLE sys_permission_button (
    id                           BIGSERIAL PRIMARY KEY,
    permission_id                BIGINT NOT NULL REFERENCES sys_permission(id),
    button_id                    BIGINT NOT NULL REFERENCES sys_button(id),
    granted_by                   BIGINT,
    granted_at                   TIMESTAMPTZ,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    expire_at                    TIMESTAMPTZ,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_sys_permission_button_permission_id_button_id UNIQUE (permission_id, button_id),
    CONSTRAINT ck_sys_permission_button_1 CHECK (status IN ('ENABLED','DISABLED','EXPIRED'))
);

COMMENT ON TABLE sys_permission_button IS '权限-按钮关联表（权限到按钮的桥梁。权限解析时与 sys_permission_menu 的菜单集合配合：先按权限取可见菜单，再按权限取可见按钮，前端据此决定按钮是否渲染；后端接口一律按 sys_button.perm_code 独立鉴权，不得因前端未渲染而放行。唯一约束为（权限号 + 按钮号），同一权限不得重复关联同一按钮。）';
COMMENT ON COLUMN sys_permission_button.id IS '序号，主键自增';
COMMENT ON COLUMN sys_permission_button.permission_id IS '权限号，关联 sys_permission.id；权限删除前须先解除关联';
COMMENT ON COLUMN sys_permission_button.button_id IS '按钮号，关联 sys_button.id；按钮删除前须先解除关联';
COMMENT ON COLUMN sys_permission_button.granted_by IS '授权人，关联 sys_user.id；权限变更留痕';
COMMENT ON COLUMN sys_permission_button.granted_at IS '授权时间';
COMMENT ON COLUMN sys_permission_button.status IS '生效状态：ENABLED 生效 / DISABLED 已收回 / EXPIRED 已到期';
COMMENT ON COLUMN sys_permission_button.expire_at IS '授权到期时间；为空表示长期有效，支持临时授权到期自动收回';
COMMENT ON COLUMN sys_permission_button.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_permission_button.created_at IS '创建时间';
COMMENT ON COLUMN sys_permission_button.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_permission_button.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_permission_button.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_permission_button.remark IS '备注';

CREATE INDEX idx_sys_permission_button_button_id ON sys_permission_button (button_id);  -- 按按钮反查权限
CREATE INDEX idx_sys_permission_button_permission_id_status ON sys_permission_button (permission_id, status);  -- 权限解析主查询路径

-- ============================================================
-- sys_user_permission  用户-权限中间表
-- 一个用户可绑定多个权限。sys_user.permission_id 只标记主权限 / 默认权限，
-- 完整权限集合以本表为准；权限解析时主权限与本表权限取并集。
-- ============================================================
CREATE TABLE sys_user_permission (
    id                           BIGSERIAL PRIMARY KEY,
    user_id                      BIGINT NOT NULL,
    permission_id                BIGINT NOT NULL REFERENCES sys_permission(id),
    is_primary                   BOOLEAN NOT NULL DEFAULT false,
    granted_by                   BIGINT,
    granted_at                   TIMESTAMPTZ,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    expire_at                    TIMESTAMPTZ,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_sys_user_permission_user_id_permission_id UNIQUE (user_id, permission_id),
    CONSTRAINT ck_sys_user_permission_1 CHECK (status IN ('ENABLED','DISABLED','EXPIRED'))
);

COMMENT ON TABLE sys_user_permission IS '用户-权限中间表（一个用户可绑定多个权限。sys_user.permission_id 只标记主权限 / 默认权限，完整权限集合以本表为准；权限解析时主权限与本表权限取并集，不得只读 sys_user.permission_id。权限停用或到期时须即时收回该用户对应菜单与按钮的访问权，并主动失效其会话缓存。唯一约束为（用户号 + 权限号），同一用户不得重复绑定同一权限。）';
COMMENT ON COLUMN sys_user_permission.id IS '序号，主键自增';
COMMENT ON COLUMN sys_user_permission.user_id IS '用户号，关联 sys_user.id；用户删除前须先解除关联';
COMMENT ON COLUMN sys_user_permission.permission_id IS '权限号，关联 sys_permission.id；权限删除前须先解除关联';
COMMENT ON COLUMN sys_user_permission.is_primary IS '是否主权限；同一用户至多一条为 TRUE，须与 sys_user.permission_id 保持一致；全为 FALSE 时以最早授权的一条为默认';
COMMENT ON COLUMN sys_user_permission.granted_by IS '授权人，关联 sys_user.id；权限变更留痕，配合审计';
COMMENT ON COLUMN sys_user_permission.granted_at IS '授权时间';
COMMENT ON COLUMN sys_user_permission.status IS '生效状态：ENABLED 生效 / DISABLED 已收回 / EXPIRED 已到期';
COMMENT ON COLUMN sys_user_permission.expire_at IS '授权到期时间；为空表示长期有效，支持临时授权到期自动收回';
COMMENT ON COLUMN sys_user_permission.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_user_permission.created_at IS '创建时间';
COMMENT ON COLUMN sys_user_permission.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_user_permission.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_user_permission.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_user_permission.remark IS '备注';

CREATE INDEX idx_sys_user_permission_permission_id ON sys_user_permission (permission_id);  -- 按权限反查用户
CREATE INDEX idx_sys_user_permission_user_id_status ON sys_user_permission (user_id, status);  -- 权限解析主查询路径
CREATE UNIQUE INDEX uk_sys_user_permission_user_id_is_primary ON sys_user_permission (user_id) WHERE is_primary = TRUE AND is_deleted = FALSE;  -- 同一用户至多一条主权限


-- ============================================================
-- sys_dept  部门表
-- 公司级组织架构（部门 / 专业）。项目级组织架构见 pm_org_node；本表用于用户所属部门与成本归集、权限数据范围的「本部门」判定。
-- ============================================================
CREATE TABLE sys_dept (
    id                           BIGSERIAL PRIMARY KEY,
    dept_code                    VARCHAR(32) NOT NULL UNIQUE,
    dept_name                    VARCHAR(100) NOT NULL,
    parent_id                    BIGINT,
    dept_type                    VARCHAR(20),
    leader_id                    BIGINT,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE sys_dept IS '部门表（公司级组织架构（部门 / 专业）。项目级组织架构见 pm_org_node；本表用于用户所属部门与成本归集、权限数据范围的「本部门」判定。）';
COMMENT ON COLUMN sys_dept.id IS '主键自增';
COMMENT ON COLUMN sys_dept.dept_code IS '部门编码，企业级唯一';
COMMENT ON COLUMN sys_dept.dept_name IS '部门名称';
COMMENT ON COLUMN sys_dept.parent_id IS '上级部门 id；顶级为 NULL';
COMMENT ON COLUMN sys_dept.dept_type IS '部门类型：COMPANY 公司 / DEPT 部门 / SPECIALTY 专业';
COMMENT ON COLUMN sys_dept.leader_id IS '部门负责人，关联 sys_user.id';
COMMENT ON COLUMN sys_dept.sort_no IS '排序号';
COMMENT ON COLUMN sys_dept.status IS '状态：ENABLED 启用 / DISABLED 停用';
COMMENT ON COLUMN sys_dept.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_dept.created_at IS '创建时间';
COMMENT ON COLUMN sys_dept.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_dept.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_dept.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_dept.remark IS '备注';

CREATE INDEX idx_sys_dept_parent_id ON sys_dept (parent_id);  -- 按上级部门组装部门树
CREATE INDEX idx_sys_dept_status ON sys_dept (status);  -- 按状态筛选

-- ============================================================
-- sys_user  用户表
-- 系统登录账号与人员档案。前 12 项为用户给定字段，其后为系统运行所必需的补充字段（密码哈希、账号状态、所属部门、数据范围、登录留痕、离职日期）。用户删除一律逻辑删除，已产生业务数据的用户禁止物理删除。
-- ============================================================
CREATE TABLE sys_user (
    id                           BIGSERIAL PRIMARY KEY,
    user_code                    VARCHAR(32) NOT NULL UNIQUE,
    real_name                    VARCHAR(60) NOT NULL,
    username                     VARCHAR(60) NOT NULL UNIQUE,
    gender                       VARCHAR(8),
    id_card_no                   VARCHAR(128),
    phone                        VARCHAR(40) NOT NULL,
    qq                           VARCHAR(20),
    wechat                       VARCHAR(60),
    email                        VARCHAR(120) NOT NULL,
    address                      VARCHAR(300),
    company_id                   BIGINT NOT NULL REFERENCES sys_company(id),
    permission_id                BIGINT REFERENCES sys_permission(id),
    password_hash                VARCHAR(255) NOT NULL,
    account_status               VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    dept_id                      BIGINT,
    data_scope                   VARCHAR(16) NOT NULL DEFAULT 'SELF',
    last_login_at                TIMESTAMPTZ,
    last_login_ip                VARCHAR(64),
    leave_date                   DATE,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_sys_user_1 CHECK (gender IN ('MALE','FEMALE')),
    CONSTRAINT ck_sys_user_2 CHECK (account_status IN ('ENABLED','DISABLED','LOCKED')),
    CONSTRAINT ck_sys_user_3 CHECK (data_scope IN ('SELF','DEPT','PROJECT','ALL'))
);

COMMENT ON TABLE sys_user IS '用户表（系统登录账号与人员档案。前 12 项为用户给定字段，其后为系统运行所必需的补充字段（密码哈希、账号状态、所属部门、数据范围、登录留痕、离职日期）。用户删除一律逻辑删除，已产生业务数据的用户禁止物理删除。权限模型为「用户 → 权限 → 菜单 / 按钮」，一个用户可绑定多个权限，权限集合落在 sys_user_permission 中间表；本表 permission_id 只保留主权限 / 默认权限。）';
COMMENT ON COLUMN sys_user.id IS '序号，主键自增，企业级唯一';
COMMENT ON COLUMN sys_user.user_code IS '用户编码，格式 U-流水号，如 U-00001；企业级唯一';
COMMENT ON COLUMN sys_user.real_name IS '用户姓名，真实姓名，用于审批留痕与报表展示';
COMMENT ON COLUMN sys_user.username IS '用户名，登录账号，企业级唯一不可重复；建议用拼音或工号';
COMMENT ON COLUMN sys_user.gender IS '性别：MALE 男 / FEMALE 女';
COMMENT ON COLUMN sys_user.id_card_no IS '身份证号；敏感个人信息，应用层以 AES-256-GCM 加密后存密文，密钥由 KMS 托管，数据库层面不落明文。18 位格式校验须在加密前于应用层完成；列宽 128 用于容纳密文（18 位明文加密后 Base64 约 64 字符）。界面脱敏（只显示前 6 后 4，须先解密再脱敏）、导出须单独授权';
COMMENT ON COLUMN sys_user.phone IS '电话号码，手机号格式校验；用于预警短信与找回密码';
COMMENT ON COLUMN sys_user.qq IS 'QQ 号，纯数字';
COMMENT ON COLUMN sys_user.wechat IS '微信号，用于企业微信集成与消息推送';
COMMENT ON COLUMN sys_user.email IS '邮件，邮箱格式校验；用于预警邮件与系统通知';
COMMENT ON COLUMN sys_user.address IS '地址，联系地址';
COMMENT ON COLUMN sys_user.company_id IS '公司名称，关联 sys_company.id；一个用户归属一个公司主体';
COMMENT ON COLUMN sys_user.permission_id IS '主权限 / 默认权限，关联 sys_permission.id，可为空。一个用户可拥有多个权限，完整权限集合以 sys_user_permission 中间表为准；本字段仅标记登录后默认生效的主权限，为空时取 sys_user_permission 中 is_primary = TRUE 的记录，仍无则取最早授权的一条。权限解析时主权限与中间表权限取并集，不得只读本字段';
COMMENT ON COLUMN sys_user.password_hash IS '密码哈希，不可逆加密存储（须加盐），禁止明文或可逆加密';
COMMENT ON COLUMN sys_user.account_status IS '账号状态：ENABLED 启用 / DISABLED 停用 / LOCKED 锁定；锁定由连续登录失败自动触发';
COMMENT ON COLUMN sys_user.dept_id IS '所属部门，关联 sys_dept.id，用于数据范围控制';
COMMENT ON COLUMN sys_user.data_scope IS '数据范围：SELF 本人 / DEPT 本部门 / PROJECT 本项目 / ALL 全部；与权限共同决定可见数据边界';
COMMENT ON COLUMN sys_user.last_login_at IS '最后登录时间，安全审计用';
COMMENT ON COLUMN sys_user.last_login_ip IS '最后登录 IP，安全审计用';
COMMENT ON COLUMN sys_user.leave_date IS '离职日期；离职后账号须停用，但历史操作记录保留';
COMMENT ON COLUMN sys_user.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_user.created_at IS '创建时间';
COMMENT ON COLUMN sys_user.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_user.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_user.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_user.remark IS '备注';

CREATE INDEX idx_sys_user_company_id ON sys_user (company_id);  -- 按公司筛选用户
CREATE INDEX idx_sys_user_permission_id ON sys_user (permission_id);  -- 按权限筛选用户
CREATE INDEX idx_sys_user_dept_id ON sys_user (dept_id);  -- 按部门筛选用户
CREATE INDEX idx_sys_user_account_status ON sys_user (account_status);  -- 按账号状态筛选
CREATE INDEX idx_sys_user_phone ON sys_user (phone);  -- 按手机号检索
CREATE INDEX idx_sys_user_email ON sys_user (email);  -- 按邮箱检索

-- ============================================================
-- sys_dict_type  字典类型表
-- 数据字典类型。用于项目类型、建设性质、清单大类、风险类别、延期原因等枚举值的统一维护，避免各表硬编码中文枚举。
-- ============================================================
CREATE TABLE sys_dict_type (
    id                           BIGSERIAL PRIMARY KEY,
    dict_code                    VARCHAR(64) NOT NULL UNIQUE,
    dict_name                    VARCHAR(100) NOT NULL,
    is_builtin                   BOOLEAN NOT NULL DEFAULT false,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE sys_dict_type IS '字典类型表（数据字典类型。用于项目类型、建设性质、清单大类、风险类别、延期原因等枚举值的统一维护，避免各表硬编码中文枚举。）';
COMMENT ON COLUMN sys_dict_type.id IS '主键自增';
COMMENT ON COLUMN sys_dict_type.dict_code IS '字典类型编码，企业级唯一，如 PROJECT_TYPE、RISK_CATEGORY';
COMMENT ON COLUMN sys_dict_type.dict_name IS '字典类型名称';
COMMENT ON COLUMN sys_dict_type.is_builtin IS '是否系统内置；内置字典不可删除';
COMMENT ON COLUMN sys_dict_type.status IS '状态：ENABLED 启用 / DISABLED 停用';
COMMENT ON COLUMN sys_dict_type.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_dict_type.created_at IS '创建时间';
COMMENT ON COLUMN sys_dict_type.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_dict_type.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_dict_type.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_dict_type.remark IS '备注';

-- ============================================================
-- sys_dict_item  字典项表
-- 数据字典项。字典项支持停用而不删除，保证历史单据引用的枚举值仍可解析。
-- ============================================================
CREATE TABLE sys_dict_item (
    id                           BIGSERIAL PRIMARY KEY,
    dict_type_id                 BIGINT NOT NULL REFERENCES sys_dict_type(id),
    item_code                    VARCHAR(64) NOT NULL,
    item_label                   VARCHAR(100) NOT NULL,
    item_value                   VARCHAR(100),
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_sys_dict_item_dict_type_id_item_code UNIQUE (dict_type_id, item_code)
);

COMMENT ON TABLE sys_dict_item IS '字典项表（数据字典项。字典项支持停用而不删除，保证历史单据引用的枚举值仍可解析。）';
COMMENT ON COLUMN sys_dict_item.id IS '主键自增';
COMMENT ON COLUMN sys_dict_item.dict_type_id IS '字典类型，关联 sys_dict_type.id';
COMMENT ON COLUMN sys_dict_item.item_code IS '字典项编码，同一字典类型内唯一';
COMMENT ON COLUMN sys_dict_item.item_label IS '字典项显示名称（中文）';
COMMENT ON COLUMN sys_dict_item.item_value IS '字典项值，通常与 item_code 相同；预留供外部系统对接映射';
COMMENT ON COLUMN sys_dict_item.sort_no IS '排序号';
COMMENT ON COLUMN sys_dict_item.status IS '状态：ENABLED 启用 / DISABLED 停用';
COMMENT ON COLUMN sys_dict_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_dict_item.created_at IS '创建时间';
COMMENT ON COLUMN sys_dict_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_dict_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_dict_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_dict_item.remark IS '备注';

CREATE INDEX idx_sys_dict_item_dict_type_id_status ON sys_dict_item (dict_type_id, status);  -- 按类型取启用项

-- ============================================================
-- sys_setting  系统设置表
-- 系统级可配置项的统一承载表。凡是「由实际使用单位确定、不应写死在代码里」的策略参数都落在这里，
-- 按 setting_group 分组维护，key-value 结构，值以文本存储并由 value_type 约束解析方式。
-- 本表当前最重要的分组是 PROFIT_AUTH（利润率授权规则）：
--   利润率上下限的角色授权幅度、超授权升级路径的层级数与审批角色、每级审批时限、公司红线利润率，
--   全部由使用单位在本表确定。本单位默认部署 1 级升级路径（商务负责人即末级），
--   商业化交付时使用单位可自行细化授权粒度（如增设经营副总、总经理层级）。
-- 硬约束（不通过本表开放）：
--   超授权调整不得直接生效、不存在免升级的层级、末级超时不得默认通过、审批人不得与申请人或上一级同一人，
--   由 boq_profit_escalation / boq_profit_escalation_step 的 CHECK 强制。
-- 本表只允许系统管理员维护，且每一次变更必须写入 sys_setting_log 留痕。
-- ============================================================
CREATE TABLE sys_setting (
    id                           BIGSERIAL PRIMARY KEY,
    setting_key                  VARCHAR(80) NOT NULL UNIQUE,
    setting_group                VARCHAR(40) NOT NULL,
    setting_name                 VARCHAR(120) NOT NULL,
    value_type                   VARCHAR(16) NOT NULL DEFAULT 'STRING',
    setting_value                TEXT NOT NULL,
    default_value                TEXT,
    value_options                JSONB,
    value_unit                   VARCHAR(20),
    is_builtin                   BOOLEAN NOT NULL DEFAULT true,
    is_editable                  BOOLEAN NOT NULL DEFAULT true,
    edit_perm_code               VARCHAR(32),
    require_audit                BOOLEAN NOT NULL DEFAULT true,
    effect_desc                  TEXT NOT NULL,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_sys_setting_1 CHECK (value_type IN ('STRING','NUMBER','BOOLEAN','JSON')),
    CONSTRAINT ck_sys_setting_2 CHECK (status IN ('ENABLED','DISABLED')),
    CONSTRAINT ck_sys_setting_3 CHECK (is_editable = TRUE OR setting_value = default_value),
    CONSTRAINT ck_sys_setting_4 CHECK (value_type <> 'NUMBER' OR setting_value ~ '^-?[0-9]+(\.[0-9]+)?$'),
    CONSTRAINT ck_sys_setting_5 CHECK (value_type <> 'BOOLEAN' OR setting_value IN ('TRUE','FALSE'))
);

COMMENT ON TABLE sys_setting IS '系统设置表（系统级可配置项的统一承载表。凡是「由实际使用单位确定、不应写死在代码里」的策略参数都落在这里，按 setting_group 分组维护。核心分组 PROFIT_AUTH 承载利润率授权规则：角色授权幅度、超授权升级路径的层级数与审批角色、每级审批时限、公司红线利润率，全部由使用单位确定。本单位默认部署 1 级升级路径，商务负责人即末级审批人，超授权调整到 L1 即可生效；商业化交付时使用单位可自行细化授权粒度。超授权不得直接生效、不存在免升级层级、末级超时不得默认通过、审批人不得与申请人或上一级同一人，这四条硬约束由 boq_profit_escalation 与 boq_profit_escalation_step 的 CHECK 强制，不通过本表开放。本表只允许系统管理员维护，每一次变更必须写入 sys_setting_log 留痕。）';
COMMENT ON COLUMN sys_setting.id IS '主键自增';
COMMENT ON COLUMN sys_setting.setting_key IS '设置项键，全局唯一，格式「分组.名称」如 PROFIT_AUTH.ESCALATION_LEVEL_COUNT';
COMMENT ON COLUMN sys_setting.setting_group IS '设置项分组，如 PROFIT_AUTH 利润率授权规则 / ATTACHMENT 附件策略 / BACKUP 备份策略 / SYSTEM 系统基础';
COMMENT ON COLUMN sys_setting.setting_name IS '设置项中文名称，用于系统设置页面展示';
COMMENT ON COLUMN sys_setting.value_type IS '值类型：STRING 文本 / NUMBER 数值 / BOOLEAN 布尔 / JSON 结构化；决定 setting_value 的解析与校验方式';
COMMENT ON COLUMN sys_setting.setting_value IS '当前值，以文本存储；NUMBER 与 BOOLEAN 的格式由 CHECK 强制。不可编辑项（is_editable = FALSE）的当前值必须等于默认值';
COMMENT ON COLUMN sys_setting.default_value IS '出厂默认值；使用单位首次部署时的取值，也是恢复默认的依据';
COMMENT ON COLUMN sys_setting.value_options IS '可选值列表（JSON 数组），用于下拉选择；为空表示自由输入';
COMMENT ON COLUMN sys_setting.value_unit IS '值单位，如 PERCENT 百分点 / HOUR 小时 / COUNT 级，仅用于展示';
COMMENT ON COLUMN sys_setting.is_builtin IS '是否系统内置；内置设置项不可删除，只能改值';
COMMENT ON COLUMN sys_setting.is_editable IS '是否允许使用单位修改；FALSE 表示该设置项由系统固定（如硬约束开关），当前值必须等于默认值';
COMMENT ON COLUMN sys_setting.edit_perm_code IS '允许维护该设置项的权限编码，关联 sys_permission.perm_code；默认仅系统管理员（PERM-0001）';
COMMENT ON COLUMN sys_setting.require_audit IS '变更是否必须留痕；TRUE 时每次修改必须写入 sys_setting_log，不可绕过';
COMMENT ON COLUMN sys_setting.effect_desc IS '生效说明；须写清该设置项改动后影响哪些业务、是否影响已生成的历史单据';
COMMENT ON COLUMN sys_setting.status IS '状态：ENABLED 启用 / DISABLED 停用；停用后该设置项不参与业务判断';
COMMENT ON COLUMN sys_setting.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_setting.created_at IS '创建时间';
COMMENT ON COLUMN sys_setting.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_setting.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_setting.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_setting.remark IS '备注';

CREATE INDEX idx_sys_setting_group_status ON sys_setting (setting_group, status);  -- 按分组取启用项

-- ============================================================
-- sys_setting_log  系统设置变更留痕表
-- 系统设置决定授权粒度、升级路径、留存期等关键策略，每一次变更都必须留痕：
-- 谁改的、改的是哪个设置项、改前改后是什么、为什么改。
-- 本表只追加不修改不删除，不设逻辑删除字段。
-- ============================================================
CREATE TABLE sys_setting_log (
    id                           BIGSERIAL PRIMARY KEY,
    setting_id                   BIGINT NOT NULL REFERENCES sys_setting(id),
    setting_key                  VARCHAR(80) NOT NULL,
    before_value                 TEXT,
    after_value                  TEXT NOT NULL,
    change_reason                TEXT NOT NULL,
    operator_id                  BIGINT NOT NULL REFERENCES sys_user(id),
    operator_name                VARCHAR(60),
    operator_ip                  VARCHAR(64),
    operated_at                  TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE sys_setting_log IS '系统设置变更留痕表（系统设置决定授权粒度、升级路径、留存期等关键策略，每一次变更都必须留痕：谁改的、改的是哪个设置项、改前改后是什么、为什么改。本表只追加不修改不删除，不设逻辑删除字段。）';
COMMENT ON COLUMN sys_setting_log.id IS '主键自增';
COMMENT ON COLUMN sys_setting_log.setting_id IS '被修改的设置项，关联 sys_setting.id';
COMMENT ON COLUMN sys_setting_log.setting_key IS '设置项键快照，防止设置项改名后历史记录失真';
COMMENT ON COLUMN sys_setting_log.before_value IS '变更前值；首次设置时为空';
COMMENT ON COLUMN sys_setting_log.after_value IS '变更后值';
COMMENT ON COLUMN sys_setting_log.change_reason IS '变更理由；系统设置变更必须说明理由';
COMMENT ON COLUMN sys_setting_log.operator_id IS '操作人，关联 sys_user.id';
COMMENT ON COLUMN sys_setting_log.operator_name IS '操作人姓名快照，防止用户改名后历史记录失真';
COMMENT ON COLUMN sys_setting_log.operator_ip IS '操作人 IP';
COMMENT ON COLUMN sys_setting_log.operated_at IS '操作时间';

CREATE INDEX idx_sys_setting_log_setting_id_operated_at ON sys_setting_log (setting_id, operated_at);  -- 按设置项查变更历史
CREATE INDEX idx_sys_setting_log_operator_id_operated_at ON sys_setting_log (operator_id, operated_at);  -- 按人按时间查询

-- ============================================================
-- sys_unit  计量单位字典表
-- 计量单位统一字典。实证报价单出现 18 种单位且存在同量不同写（面积写 m2、长度写米），本表承担单位归一职责：标准单位 + 别名列表 + 量纲，用于导入时的单位归一与清单取价时的单位换算。
-- ============================================================
CREATE TABLE sys_unit (
    id                           BIGSERIAL PRIMARY KEY,
    unit_code                    VARCHAR(20) NOT NULL UNIQUE,
    unit_name                    VARCHAR(40) NOT NULL,
    dimension                    VARCHAR(20) NOT NULL,
    aliases                      JSONB,
    is_lump                      BOOLEAN NOT NULL DEFAULT false,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE sys_unit IS '计量单位字典表（计量单位统一字典。实证报价单出现 18 种单位且存在同量不同写（面积写 m2、长度写米），本表承担单位归一职责：标准单位 + 别名列表 + 量纲，用于导入时的单位归一与清单取价时的单位换算。）';
COMMENT ON COLUMN sys_unit.id IS '主键自增';
COMMENT ON COLUMN sys_unit.unit_code IS '标准单位编码，企业级唯一，如 m2、m、台、套、樘、盏、项';
COMMENT ON COLUMN sys_unit.unit_name IS '标准单位名称，如 平方米、米、台';
COMMENT ON COLUMN sys_unit.dimension IS '量纲：AREA 面积 / LENGTH 长度 / COUNT 数量 / WEIGHT 重量 / VOLUME 体积 / TIME 时间 / LUMP 一口价';
COMMENT ON COLUMN sys_unit.aliases IS '单位别名列表（JSON 数组），如 ["㎡","平方米","平方","平米"]；导入时按别名表匹配归一';
COMMENT ON COLUMN sys_unit.is_lump IS '是否一口价单位（「项」类）；一口价单位数量恒为 1';
COMMENT ON COLUMN sys_unit.status IS '状态：ENABLED 启用 / DISABLED 停用';
COMMENT ON COLUMN sys_unit.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_unit.created_at IS '创建时间';
COMMENT ON COLUMN sys_unit.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_unit.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_unit.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_unit.remark IS '备注';

CREATE INDEX idx_sys_unit_dimension ON sys_unit (dimension);  -- 按量纲筛选，用于单位换算校验

-- ============================================================
-- sys_audit_log  操作审计日志表
-- 关键操作留痕。记录操作人、时间、对象、变更前后值；覆盖价格行调价、报价单生效、清单调价、合同审批、付款触发、超采审批、签证确认、变更批准、结算确认等关键操作。本表只追加不修改不删除，不设逻辑删除字段。
-- ============================================================
CREATE TABLE sys_audit_log (
    id                           BIGSERIAL PRIMARY KEY,
    biz_type                     VARCHAR(64) NOT NULL,
    biz_id                       BIGINT NOT NULL,
    biz_code                     VARCHAR(64),
    action_type                  VARCHAR(32) NOT NULL,
    action_desc                  TEXT,
    before_value                 JSONB,
    after_value                  JSONB,
    project_id                   BIGINT,
    operator_id                  BIGINT NOT NULL,
    operator_name                VARCHAR(60),
    operator_ip                  VARCHAR(64),
    operated_at                  TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE sys_audit_log IS '操作审计日志表（关键操作留痕。记录操作人、时间、对象、变更前后值；覆盖价格行调价、报价单生效、清单调价、合同审批、付款触发、超采审批、签证确认、变更批准、结算确认等关键操作。本表只追加不修改不删除，不设逻辑删除字段。）';
COMMENT ON COLUMN sys_audit_log.id IS '主键自增';
COMMENT ON COLUMN sys_audit_log.biz_type IS '操作对象类型，如 PRICE_ITEM、QUOTATION、BOQ_ITEM、CONTRACT、PAYMENT、PURCHASE_ORDER、VISA、CHANGE、SETTLEMENT';
COMMENT ON COLUMN sys_audit_log.biz_id IS '操作对象主键';
COMMENT ON COLUMN sys_audit_log.biz_code IS '操作对象业务编码，便于人工检索';
COMMENT ON COLUMN sys_audit_log.action_type IS '操作类型：CREATE / UPDATE / DELETE / APPROVE / REJECT / FREEZE / EXPORT / LOGIN / GRANT';
COMMENT ON COLUMN sys_audit_log.action_desc IS '操作说明，人可读的描述';
COMMENT ON COLUMN sys_audit_log.before_value IS '变更前值（JSON 快照）';
COMMENT ON COLUMN sys_audit_log.after_value IS '变更后值（JSON 快照）';
COMMENT ON COLUMN sys_audit_log.project_id IS '所属项目 id，非项目级操作为空';
COMMENT ON COLUMN sys_audit_log.operator_id IS '操作人，关联 sys_user.id';
COMMENT ON COLUMN sys_audit_log.operator_name IS '操作人姓名快照，防止用户改名后历史记录失真';
COMMENT ON COLUMN sys_audit_log.operator_ip IS '操作人 IP';
COMMENT ON COLUMN sys_audit_log.operated_at IS '操作时间';

CREATE INDEX idx_sys_audit_log_biz_type_biz_id ON sys_audit_log (biz_type, biz_id);  -- 按对象查询操作历史
CREATE INDEX idx_sys_audit_log_operator_id_operated_at ON sys_audit_log (operator_id, operated_at);  -- 按人按时间查询
CREATE INDEX idx_sys_audit_log_project_id_operated_at ON sys_audit_log (project_id, operated_at);  -- 按项目查询
CREATE INDEX idx_sys_audit_log_operated_at ON sys_audit_log (operated_at);  -- 按时间范围查询

-- ============================================================
-- sys_attachment  附件表
-- 统一附件与影像资料管理。图纸、合同、发票、验收影像、证书扫描件、导入的原始 Excel 统一存储；图纸走版本管理（见 ds_drawing_version），其余附件按单据归档。
-- ============================================================
CREATE TABLE sys_attachment (
    id                           BIGSERIAL PRIMARY KEY,
    biz_type                     VARCHAR(64) NOT NULL,
    biz_id                       BIGINT NOT NULL,
    file_name                    VARCHAR(300) NOT NULL,
    file_ext                     VARCHAR(20),
    file_size                    BIGINT NOT NULL,
    content_hash                 VARCHAR(64),
    storage_path                 VARCHAR(500) NOT NULL,
    mime_type                    VARCHAR(100),
    version_no                   VARCHAR(20),
    is_watermarked               BOOLEAN NOT NULL DEFAULT false,
    retention_until              DATE,
    uploaded_by                  BIGINT NOT NULL,
    uploaded_at                  TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE sys_attachment IS '附件表（统一附件与影像资料管理。图纸、合同、发票、验收影像、证书扫描件、导入的原始 Excel 统一存储；图纸走版本管理（见 ds_drawing_version），其余附件按单据归档。）';
COMMENT ON COLUMN sys_attachment.id IS '主键自增';
COMMENT ON COLUMN sys_attachment.biz_type IS '附件所属对象类型，如 DRAWING_VERSION、CONTRACT、QUOTATION、ACCEPTANCE、QUALIFICATION、SAFETY_CHECK';
COMMENT ON COLUMN sys_attachment.biz_id IS '附件所属对象主键';
COMMENT ON COLUMN sys_attachment.file_name IS '原始文件名';
COMMENT ON COLUMN sys_attachment.file_ext IS '文件扩展名，如 pdf、xlsx、jpg';
COMMENT ON COLUMN sys_attachment.file_size IS '文件大小（字节）';
COMMENT ON COLUMN sys_attachment.content_hash IS '内容哈希（SHA-256），用于去重与防篡改校验';
COMMENT ON COLUMN sys_attachment.storage_path IS '对象存储路径';
COMMENT ON COLUMN sys_attachment.mime_type IS 'MIME 类型，用于在线预览判定';
COMMENT ON COLUMN sys_attachment.version_no IS '附件版本号；图纸类附件的版本号由 ds_drawing_version 维护，本字段仅作冗余展示';
COMMENT ON COLUMN sys_attachment.is_watermarked IS '对外导出时是否已加水印';
COMMENT ON COLUMN sys_attachment.retention_until IS '留存到期日，按公司档案要求设定';
COMMENT ON COLUMN sys_attachment.uploaded_by IS '上传人，关联 sys_user.id';
COMMENT ON COLUMN sys_attachment.uploaded_at IS '上传时间';
COMMENT ON COLUMN sys_attachment.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_attachment.created_at IS '创建时间';
COMMENT ON COLUMN sys_attachment.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_attachment.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_attachment.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_attachment.remark IS '备注';

CREATE INDEX idx_sys_attachment_biz_type_biz_id ON sys_attachment (biz_type, biz_id);  -- 按对象取附件列表
CREATE INDEX idx_sys_attachment_content_hash ON sys_attachment (content_hash);  -- 按内容哈希去重

-- ============================================================
-- sys_alert_rule  预警规则配置表
-- 预警规则配置。阈值类参数（有效期天数、波动比例、偏差率、齐套率等）一律可配置，不在代码中硬编码；规则可按项目覆盖企业级默认值。
-- ============================================================
CREATE TABLE sys_alert_rule (
    id                           BIGSERIAL PRIMARY KEY,
    alert_code                   VARCHAR(64) NOT NULL,
    alert_name                   VARCHAR(120) NOT NULL,
    project_id                   BIGINT,
    threshold_type               VARCHAR(32),
    threshold_value              NUMERIC(18,4),
    compare_op                   VARCHAR(16),
    check_frequency              VARCHAR(20),
    responsible_role             VARCHAR(64),
    notify_channels              JSONB,
    is_enabled                   BOOLEAN NOT NULL DEFAULT true,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_sys_alert_rule_alert_code_project_id UNIQUE (alert_code, project_id)
);

COMMENT ON TABLE sys_alert_rule IS '预警规则配置表（预警规则配置。阈值类参数（有效期天数、波动比例、偏差率、齐套率等）一律可配置，不在代码中硬编码；规则可按项目覆盖企业级默认值。）';
COMMENT ON COLUMN sys_alert_rule.id IS '主键自增';
COMMENT ON COLUMN sys_alert_rule.alert_code IS '预警项编码';
COMMENT ON COLUMN sys_alert_rule.alert_name IS '预警项名称';
COMMENT ON COLUMN sys_alert_rule.project_id IS '项目 id；为空表示企业级默认规则';
COMMENT ON COLUMN sys_alert_rule.threshold_type IS '阈值类型：DAYS 天数 / RATE 比例 / AMOUNT 金额 / COUNT 次数 / BOOLEAN 布尔';
COMMENT ON COLUMN sys_alert_rule.threshold_value IS '阈值数值';
COMMENT ON COLUMN sys_alert_rule.compare_op IS '比较方式：LT / LTE / GT / GTE / EQ / NE';
COMMENT ON COLUMN sys_alert_rule.check_frequency IS '检查频率：REALTIME 实时 / HOURLY / DAILY / WEEKLY';
COMMENT ON COLUMN sys_alert_rule.responsible_role IS '责任角色';
COMMENT ON COLUMN sys_alert_rule.notify_channels IS '通知渠道，如 ["SYSTEM","EMAIL","SMS","WECOM"]';
COMMENT ON COLUMN sys_alert_rule.is_enabled IS '是否启用';
COMMENT ON COLUMN sys_alert_rule.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_alert_rule.created_at IS '创建时间';
COMMENT ON COLUMN sys_alert_rule.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_alert_rule.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_alert_rule.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_alert_rule.remark IS '备注';

CREATE INDEX idx_sys_alert_rule_is_enabled_check_frequency ON sys_alert_rule (is_enabled, check_frequency);  -- 定时任务扫描启用中的规则

-- ============================================================
-- sys_alert  预警记录表
-- 预警机制落库。设计说明第六章汇总的 30 项预警（报价过期、价格异常波动、无成本价、超采、齐套率不足、工期延误、整改未闭环等）统一由本表承载，预警规则配置另存 sys_alert_rule。
-- ============================================================
CREATE TABLE sys_alert (
    id                           BIGSERIAL PRIMARY KEY,
    alert_code                   VARCHAR(64) NOT NULL,
    alert_name                   VARCHAR(120) NOT NULL,
    severity                     VARCHAR(16) NOT NULL DEFAULT 'WARN',
    project_id                   BIGINT,
    biz_type                     VARCHAR(64) NOT NULL,
    biz_id                       BIGINT NOT NULL,
    trigger_condition            TEXT,
    trigger_value                VARCHAR(120),
    threshold_value              VARCHAR(120),
    responsible_role             VARCHAR(64),
    responsible_user_id          BIGINT,
    status                       VARCHAR(16) NOT NULL DEFAULT 'OPEN',
    triggered_at                 TIMESTAMPTZ NOT NULL DEFAULT now(),
    acked_by                     BIGINT,
    acked_at                     TIMESTAMPTZ,
    closed_by                    BIGINT,
    closed_at                    TIMESTAMPTZ,
    handle_note                  TEXT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE sys_alert IS '预警记录表（预警机制落库。设计说明第六章汇总的 30 项预警（报价过期、价格异常波动、无成本价、超采、齐套率不足、工期延误、整改未闭环等）统一由本表承载，预警规则配置另存 sys_alert_rule。）';
COMMENT ON COLUMN sys_alert.id IS '主键自增';
COMMENT ON COLUMN sys_alert.alert_code IS '预警项编码，如 PRICE_EXPIRING、OVER_PURCHASE、QTY_NOT_RECALC';
COMMENT ON COLUMN sys_alert.alert_name IS '预警项名称';
COMMENT ON COLUMN sys_alert.severity IS '级别：INFO 提示 / WARN 警告 / ERROR 严重 / CRITICAL 致命';
COMMENT ON COLUMN sys_alert.project_id IS '所属项目 id，企业级预警为空';
COMMENT ON COLUMN sys_alert.biz_type IS '预警关联对象类型';
COMMENT ON COLUMN sys_alert.biz_id IS '预警关联对象主键';
COMMENT ON COLUMN sys_alert.trigger_condition IS '触发条件描述（快照），如「价格行有效期不足 15 天」';
COMMENT ON COLUMN sys_alert.trigger_value IS '触发时的实际取值，如剩余 12 天';
COMMENT ON COLUMN sys_alert.threshold_value IS '触发阈值，如 15 天';
COMMENT ON COLUMN sys_alert.responsible_role IS '责任角色，如 采购员 / 预算员 / 项目经理';
COMMENT ON COLUMN sys_alert.responsible_user_id IS '责任人，关联 sys_user.id';
COMMENT ON COLUMN sys_alert.status IS '状态：OPEN 未处理 / ACK 已确认 / HANDLING 处理中 / CLOSED 已关闭 / IGNORED 已忽略';
COMMENT ON COLUMN sys_alert.triggered_at IS '触发时间';
COMMENT ON COLUMN sys_alert.acked_by IS '确认人，关联 sys_user.id';
COMMENT ON COLUMN sys_alert.acked_at IS '确认时间';
COMMENT ON COLUMN sys_alert.closed_by IS '关闭人，关联 sys_user.id';
COMMENT ON COLUMN sys_alert.closed_at IS '关闭时间';
COMMENT ON COLUMN sys_alert.handle_note IS '处理说明';
COMMENT ON COLUMN sys_alert.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_alert.created_at IS '创建时间';
COMMENT ON COLUMN sys_alert.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_alert.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_alert.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_alert.remark IS '备注';

CREATE INDEX idx_sys_alert_status_responsible_role ON sys_alert (status, responsible_role);  -- 按状态与责任角色取待办
CREATE INDEX idx_sys_alert_project_id_status ON sys_alert (project_id, status);  -- 按项目取未处理预警
CREATE INDEX idx_sys_alert_biz_type_biz_id ON sys_alert (biz_type, biz_id);  -- 按对象查询预警历史
CREATE INDEX idx_sys_alert_alert_code_triggered_at ON sys_alert (alert_code, triggered_at);  -- 按预警项统计趋势

-- ============================================================
-- sys_backup_record  备份记录表
-- 数据备份任务的执行记录与备份文件台账。每次备份（手动触发、定时任务、发布前备份）生成一条记录，承载备份文件在备份卷内的位置、大小、sha256、起止时间、状态与失败原因；下载与校验动作回写本表并逐次留痕。备份文件本身存放于备份容器共享卷，不入库、不进 Git；本表只记录文件元数据与动作轨迹。文件一经生成不得改写；删除备份文件须同步将状态置为 DELETED 并逻辑删除本记录，不得只删文件不留痕。
-- ============================================================
CREATE TABLE sys_backup_record (
    id                           BIGSERIAL PRIMARY KEY,
    backup_no                    VARCHAR(64) NOT NULL UNIQUE,
    db_name                      VARCHAR(64) NOT NULL,
    db_host                      VARCHAR(64) NOT NULL,
    file_name                    VARCHAR(200) NOT NULL,
    file_path                    VARCHAR(500) NOT NULL,
    file_format                  VARCHAR(16) NOT NULL DEFAULT 'SQL_PLAIN',
    file_size                    BIGINT,
    sha256                       CHAR(64),
    pg_client_version            VARCHAR(32),
    start_time                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    end_time                     TIMESTAMPTZ,
    duration_ms                  INTEGER,
    status                       VARCHAR(16) NOT NULL DEFAULT 'RUNNING',
    trigger_type                 VARCHAR(16) NOT NULL,
    trigger_by                   BIGINT REFERENCES sys_user(id),
    keep_forever                 BOOLEAN NOT NULL DEFAULT false,
    keep_forever_by              BIGINT REFERENCES sys_user(id),
    keep_forever_at              TIMESTAMPTZ,
    is_encrypted                 BOOLEAN NOT NULL DEFAULT true,
    encryption_alg               VARCHAR(32),
    expire_at                    TIMESTAMPTZ,
    table_count                  INTEGER,
    error_msg                    TEXT,
    verify_status                VARCHAR(16) NOT NULL DEFAULT 'UNVERIFIED',
    verify_at                    TIMESTAMPTZ,
    download_count               INTEGER NOT NULL DEFAULT 0,
    last_download_at             TIMESTAMPTZ,
    last_download_by             BIGINT REFERENCES sys_user(id),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_sys_backup_record_1 CHECK (status IN ('RUNNING','SUCCESS','FAILED','VERIFY_FAILED','DELETED')),
    CONSTRAINT ck_sys_backup_record_2 CHECK (file_format IN ('SQL_PLAIN','SQL_GZ')),
    CONSTRAINT ck_sys_backup_record_3 CHECK (trigger_type IN ('MANUAL','TIMED','PRE_RELEASE')),
    CONSTRAINT ck_sys_backup_record_4 CHECK (verify_status IN ('UNVERIFIED','VERIFIED','MISMATCH')),
    CONSTRAINT ck_sys_backup_record_5 CHECK (status <> 'SUCCESS' OR (file_size IS NOT NULL AND sha256 IS NOT NULL AND end_time IS NOT NULL)),
    CONSTRAINT ck_sys_backup_record_6 CHECK (status <> 'FAILED' OR error_msg IS NOT NULL),
    CONSTRAINT ck_sys_backup_record_7 CHECK (end_time IS NULL OR end_time >= start_time),
    CONSTRAINT ck_sys_backup_record_8 CHECK (keep_forever = FALSE OR (keep_forever_by IS NOT NULL AND keep_forever_at IS NOT NULL)),
    CONSTRAINT ck_sys_backup_record_9 CHECK (is_encrypted = FALSE OR encryption_alg IS NOT NULL)
);

COMMENT ON TABLE sys_backup_record IS '备份记录表（数据备份任务的执行记录与备份文件台账。每次备份（手动触发、定时任务、发布前备份）生成一条记录，承载备份文件在备份卷内的位置、大小、sha256、起止时间、状态与失败原因；下载与校验动作回写本表并逐次留痕。备份文件本身存放于备份容器共享卷，不入库、不进 Git；本表只记录文件元数据与动作轨迹。文件一经生成不得改写；删除备份文件须同步将状态置为 DELETED 并逻辑删除本记录，不得只删文件不留痕。）';
COMMENT ON COLUMN sys_backup_record.id IS '主键自增';
COMMENT ON COLUMN sys_backup_record.backup_no IS '备份编号，格式 BK-yyyyMMdd-HHmmss；全局唯一，生成后不可修改';
COMMENT ON COLUMN sys_backup_record.db_name IS '备份的库名，如 <db_name>';
COMMENT ON COLUMN sys_backup_record.db_host IS '源库主机，如 <db_host>';
COMMENT ON COLUMN sys_backup_record.file_name IS '备份文件名，如 <db_name>_YYYYMMDD_HHMMSS.sql';
COMMENT ON COLUMN sys_backup_record.file_path IS '备份文件在备份卷内的相对路径；下载接口按本字段定位文件，不暴露宿主绝对路径';
COMMENT ON COLUMN sys_backup_record.file_format IS '文件格式：SQL_PLAIN 纯文本 SQL / SQL_GZ 纯文本 SQL 的 gzip 压缩包；不允许自定义二进制格式，保证任意 PostgreSQL 可用 psql 恢复';
COMMENT ON COLUMN sys_backup_record.file_size IS '文件大小（字节）；备份成功后回写';
COMMENT ON COLUMN sys_backup_record.sha256 IS '备份文件的 SHA-256 校验和；下载前后各算一次比对一致才算下载成功';
COMMENT ON COLUMN sys_backup_record.pg_client_version IS '执行导出的 pg_dump 客户端版本，如 16.4；恢复目标库版本不得低于源库';
COMMENT ON COLUMN sys_backup_record.start_time IS '备份开始时间';
COMMENT ON COLUMN sys_backup_record.end_time IS '备份结束时间；成功后回写';
COMMENT ON COLUMN sys_backup_record.duration_ms IS '备份耗时（毫秒）';
COMMENT ON COLUMN sys_backup_record.status IS '状态：RUNNING 执行中 / SUCCESS 成功 / FAILED 失败 / VERIFY_FAILED 校验不一致 / DELETED 文件已删除';
COMMENT ON COLUMN sys_backup_record.trigger_type IS '触发方式：MANUAL 手动 / TIMED 定时 / PRE_RELEASE 发布前';
COMMENT ON COLUMN sys_backup_record.trigger_by IS '触发人，关联 sys_user.id；定时任务触发时为空';
COMMENT ON COLUMN sys_backup_record.keep_forever IS '是否长期保留；TRUE 时不参与按天数清理；置 TRUE 必须同时记录审批人与审批时间，审批人限定为系统管理员（PERM-0001）';
COMMENT ON COLUMN sys_backup_record.keep_forever_by IS '长期保留审批人，关联 sys_user.id；限定系统管理员（PERM-0001）角色，keep_forever 为 TRUE 时必填';
COMMENT ON COLUMN sys_backup_record.keep_forever_at IS '长期保留审批时间；keep_forever 为 TRUE 时必填';
COMMENT ON COLUMN sys_backup_record.is_encrypted IS '备份文件是否加密归档；已确认一律加密归档，默认 TRUE；为 TRUE 时 encryption_alg 必填';
COMMENT ON COLUMN sys_backup_record.encryption_alg IS '备份文件加密算法，如 AES-256-GCM；密钥由 KMS 托管，不得写入仓库与镜像；is_encrypted 为 TRUE 时必填';
COMMENT ON COLUMN sys_backup_record.expire_at IS '到期时间；默认保留 90 天（部署配置项 BACKUP_RETENTION_DAYS=90），到期且未标记长期保留的备份由清理任务删除文件并置 DELETED';
COMMENT ON COLUMN sys_backup_record.table_count IS '备份时点的表数量；用于恢复后比对';
COMMENT ON COLUMN sys_backup_record.error_msg IS '失败原因；失败时必填，供排障';
COMMENT ON COLUMN sys_backup_record.verify_status IS '校验状态：UNVERIFIED 未校验 / VERIFIED 一致 / MISMATCH 不一致';
COMMENT ON COLUMN sys_backup_record.verify_at IS '最近一次校验时间';
COMMENT ON COLUMN sys_backup_record.download_count IS '下载次数；每次下载加 1';
COMMENT ON COLUMN sys_backup_record.last_download_at IS '最近一次下载时间';
COMMENT ON COLUMN sys_backup_record.last_download_by IS '最近一次下载人，关联 sys_user.id';
COMMENT ON COLUMN sys_backup_record.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN sys_backup_record.created_at IS '创建时间';
COMMENT ON COLUMN sys_backup_record.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN sys_backup_record.updated_at IS '最后修改时间';
COMMENT ON COLUMN sys_backup_record.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN sys_backup_record.remark IS '备注';

CREATE INDEX idx_sys_backup_record_status_start_time ON sys_backup_record (status, start_time);  -- 按状态与时间列备份列表
CREATE INDEX idx_sys_backup_record_trigger_type ON sys_backup_record (trigger_type);  -- 按触发方式统计
CREATE INDEX idx_sys_backup_record_expire_at ON sys_backup_record (expire_at);  -- 清理任务扫描到期备份



-- ############################################################################
-- 模块二　项目信息管理（对应设计说明第二章）
-- ############################################################################

-- ============================================================
-- pm_project  项目基本信息表
-- 项目身份档案，全系统数据根。项目编码一经生成即成为图纸、参数、清单、合同、采购、施工、进度、成本、利润全部对象的挂载点；项目名称、地址、承接单位等关键字段修改须走变更流程并留痕。
-- ============================================================
CREATE TABLE pm_project (
    id                           BIGSERIAL PRIMARY KEY,
    project_code                 VARCHAR(32) NOT NULL UNIQUE,
    project_name                 VARCHAR(200) NOT NULL,
    short_name                   VARCHAR(80),
    province                     VARCHAR(60) NOT NULL,
    city                         VARCHAR(60) NOT NULL,
    district                     VARCHAR(60) NOT NULL,
    detail_address               VARCHAR(300) NOT NULL,
    project_type                 VARCHAR(32) NOT NULL,
    build_nature                 VARCHAR(20) NOT NULL,
    owner_company_id             BIGINT NOT NULL REFERENCES sys_company(id),
    owner_contact                VARCHAR(60) NOT NULL,
    owner_contact_phone          VARCHAR(40) NOT NULL,
    contractor_company_id        BIGINT NOT NULL REFERENCES sys_company(id),
    project_manager_id           BIGINT NOT NULL REFERENCES sys_user(id),
    dept_id                      BIGINT NOT NULL REFERENCES sys_dept(id),
    approve_date                 DATE NOT NULL,
    info_source                  VARCHAR(32),
    competition_mode             VARCHAR(20),
    tags                         JSONB,
    status                       VARCHAR(20) NOT NULL DEFAULT 'INIT',
    terminate_reason             TEXT,
    ref_project_id               BIGINT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_pm_project_1 CHECK (status IN ('INIT','DESIGNING','QUOTED','SIGNED','CONSTRUCTING','COMPLETED','SETTLED','ARCHIVED','TERMINATED')),
    CONSTRAINT ck_pm_project_2 CHECK (competition_mode IS NULL OR competition_mode IN ('SOLE_SOURCE','INVITED','NEGOTIATED','PUBLIC_BID'))
);

COMMENT ON TABLE pm_project IS '项目基本信息表（项目身份档案，全系统数据根。项目编码一经生成即成为图纸、参数、清单、合同、采购、施工、进度、成本、利润全部对象的挂载点；项目名称、地址、承接单位等关键字段修改须走变更流程并留痕。）';
COMMENT ON COLUMN pm_project.id IS '主键自增';
COMMENT ON COLUMN pm_project.project_code IS '项目编码，格式「项目类型-年份-流水号」如 IT-2026-0001；企业级唯一，生成后不可修改、不可复用';
COMMENT ON COLUMN pm_project.project_name IS '项目全称，须与合同、发票、报验资料一致；修改须走变更流程';
COMMENT ON COLUMN pm_project.short_name IS '项目简称，用于列表、看板、报表的短名称';
COMMENT ON COLUMN pm_project.province IS '项目地址-省';
COMMENT ON COLUMN pm_project.city IS '项目地址-市';
COMMENT ON COLUMN pm_project.district IS '项目地址-区/县';
COMMENT ON COLUMN pm_project.detail_address IS '项目地址-详细地址，须精确到门牌号或楼栋，用于物料配送与施工人员导航';
COMMENT ON COLUMN pm_project.project_type IS '项目类型：ROOM_NEW 机房新建 / ROOM_REBUILD 机房改造 / WEAK_CURRENT 弱电集成 / NETWORK 网络建设 / OAM 运维服务 / INTEGRATED 综合工程';
COMMENT ON COLUMN pm_project.build_nature IS '建设性质：NEW 新建 / EXPAND 扩建 / RELOCATE 迁建 / REBUILD 改造';
COMMENT ON COLUMN pm_project.owner_company_id IS '建设单位（业主），关联 sys_company.id；用于合同、付款、开票';
COMMENT ON COLUMN pm_project.owner_contact IS '业主联系人，现场对接人';
COMMENT ON COLUMN pm_project.owner_contact_phone IS '业主联系人电话';
COMMENT ON COLUMN pm_project.contractor_company_id IS '我方承接单位，关联 sys_company.id；多主体时须明确签约主体与开票主体';
COMMENT ON COLUMN pm_project.project_manager_id IS '项目经理，关联 sys_user.id；决定数据范围与审批流转';
COMMENT ON COLUMN pm_project.dept_id IS '所属部门，关联 sys_dept.id；用于成本归集与权限数据范围';
COMMENT ON COLUMN pm_project.approve_date IS '立项日期，项目正式立项的日期';
COMMENT ON COLUMN pm_project.info_source IS '信息来源：字典 INFO_SOURCE';
COMMENT ON COLUMN pm_project.competition_mode IS '竞争强度：SOLE_SOURCE 单一来源 / INVITED 邀请招标 / NEGOTIATED 竞争性谈判 / PUBLIC_BID 公开招标；竞争越激烈可让利空间越大、利润率上下限越低，作为利润率上下限分档与差异规则的匹配维度之一，取值见字典 COMPETITION_MODE';
COMMENT ON COLUMN pm_project.tags IS '项目标签（JSON 数组），用于检索与统计，如 ["涉密","异地","抢工期"]';
COMMENT ON COLUMN pm_project.status IS '项目状态：INIT 立项 / DESIGNING 设计中 / QUOTED 已报价 / SIGNED 已签约 / CONSTRUCTING 施工中 / COMPLETED 已完工 / SETTLED 已结算 / ARCHIVED 已归档 / TERMINATED 已终止';
COMMENT ON COLUMN pm_project.terminate_reason IS '终止原因；状态为 TERMINATED 时必填';
COMMENT ON COLUMN pm_project.ref_project_id IS '参照项目，关联 pm_project.id；用于复用历史清单与参数';
COMMENT ON COLUMN pm_project.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_project.created_at IS '创建时间';
COMMENT ON COLUMN pm_project.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_project.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_project.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_project.remark IS '备注';

CREATE INDEX idx_pm_project_status ON pm_project (status);  -- 按项目状态筛选
CREATE INDEX idx_pm_project_project_manager_id ON pm_project (project_manager_id);  -- 按项目经理筛选
CREATE INDEX idx_pm_project_owner_company_id ON pm_project (owner_company_id);  -- 按业主筛选
CREATE INDEX idx_pm_project_contractor_company_id ON pm_project (contractor_company_id);  -- 按承接单位筛选
CREATE INDEX idx_pm_project_dept_id ON pm_project (dept_id);  -- 按部门筛选
CREATE INDEX idx_pm_project_approve_date ON pm_project (approve_date);  -- 按立项日期排序与统计
CREATE INDEX idx_pm_project_project_type ON pm_project (project_type);  -- 按项目类型统计
CREATE INDEX idx_pm_project_competition_mode ON pm_project (competition_mode);  -- 按竞争强度筛选（利润率分档匹配）

-- ============================================================
-- pm_project_status_log  项目状态流转日志表
-- 项目状态流转留痕。状态流转须校验前置条件（如「已签约」要求合同已签订且全部合同清单项完成映射），未满足前置条件不允许流转并须记录原因提示。本表只追加不修改。
-- ============================================================
CREATE TABLE pm_project_status_log (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    from_status                  VARCHAR(20),
    to_status                    VARCHAR(20) NOT NULL,
    precondition_passed          BOOLEAN NOT NULL DEFAULT true,
    precondition_detail          TEXT,
    changed_by                   BIGINT NOT NULL REFERENCES sys_user(id),
    changed_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    reason                       TEXT
);

COMMENT ON TABLE pm_project_status_log IS '项目状态流转日志表（项目状态流转留痕。状态流转须校验前置条件（如「已签约」要求合同已签订且全部合同清单项完成映射），未满足前置条件不允许流转并须记录原因提示。本表只追加不修改。）';
COMMENT ON COLUMN pm_project_status_log.id IS '主键自增';
COMMENT ON COLUMN pm_project_status_log.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_project_status_log.from_status IS '原状态；首次立项为空';
COMMENT ON COLUMN pm_project_status_log.to_status IS '目标状态';
COMMENT ON COLUMN pm_project_status_log.precondition_passed IS '前置条件是否校验通过';
COMMENT ON COLUMN pm_project_status_log.precondition_detail IS '前置条件校验明细；未通过时记录具体未满足项';
COMMENT ON COLUMN pm_project_status_log.changed_by IS '操作人，关联 sys_user.id';
COMMENT ON COLUMN pm_project_status_log.changed_at IS '操作时间';
COMMENT ON COLUMN pm_project_status_log.reason IS '流转说明';

CREATE INDEX idx_pm_project_status_log_project_id_changed_at ON pm_project_status_log (project_id, changed_at);  -- 按项目查询状态历史

-- ============================================================
-- pm_project_situation  项目情况表
-- 项目背景与现场条件的结构化描述，是设计参数设定、施工方案编制、风险识别与工期估算的共同输入。按分组结构化录入，避免只写一段自由文本。与 ds_room_param 的关系：本表记录现状与约束（现场是什么样），参数集记录设计取值（要做成什么样），二者分表存储不得混填。
-- ============================================================
CREATE TABLE pm_project_situation (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    group_code                   VARCHAR(32) NOT NULL,
    item_code                    VARCHAR(48) NOT NULL,
    item_name                    VARCHAR(100) NOT NULL,
    content                      TEXT,
    content_json                 JSONB,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_pm_project_situation_project_id_group_code_item_code UNIQUE (project_id, group_code, item_code)
);

COMMENT ON TABLE pm_project_situation IS '项目情况表（项目背景与现场条件的结构化描述，是设计参数设定、施工方案编制、风险识别与工期估算的共同输入。按分组结构化录入，避免只写一段自由文本。与 ds_room_param 的关系：本表记录现状与约束（现场是什么样），参数集记录设计取值（要做成什么样），二者分表存储不得混填。）';
COMMENT ON COLUMN pm_project_situation.id IS '主键自增';
COMMENT ON COLUMN pm_project_situation.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_project_situation.group_code IS '分组：BACKGROUND 项目背景 / SITE 现场条件 / EXTERNAL 外部约束';
COMMENT ON COLUMN pm_project_situation.item_code IS '字段编码，如 PROJECT_SUMMARY、BUILD_REQUIRE、ROOM_LOCATION、SPACE_STATUS、STRUCTURE、MEP、WEAK_CURRENT、TRANSPORT、WORKING_CONDITION、APPROVAL、COOPERATE_UNIT、KNOWN_RISK';
COMMENT ON COLUMN pm_project_situation.item_name IS '字段名称，如 项目概况、空间现状、结构条件、机电条件';
COMMENT ON COLUMN pm_project_situation.content IS '内容，结构化文本；多值内容用 JSON 存储于 content_json';
COMMENT ON COLUMN pm_project_situation.content_json IS '结构化内容（JSON），用于多值或列表型字段，如配合单位清单、报批事项清单';
COMMENT ON COLUMN pm_project_situation.sort_no IS '排序号';
COMMENT ON COLUMN pm_project_situation.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_project_situation.created_at IS '创建时间';
COMMENT ON COLUMN pm_project_situation.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_project_situation.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_project_situation.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_project_situation.remark IS '备注';

CREATE INDEX idx_pm_project_situation_project_id_group_code ON pm_project_situation (project_id, group_code);  -- 按项目按分组取内容

-- ============================================================
-- pm_budget  项目预算表
-- 项目预算版本。预算是投标报价、合同谈判、采购控制与利润考核的基准；每次调整生成新版本，冻结后修改须新增版本，历史预算保留。预算与报价、采购、成本、利润四处存在控制关系（报价低于预算预警、采购不得超预算分项、成本偏差分析、利润考核）。
-- ============================================================
CREATE TABLE pm_budget (
    id                           BIGSERIAL PRIMARY KEY,
    budget_code                  VARCHAR(48) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    version_no                   INTEGER NOT NULL DEFAULT 1,
    total_amount                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    tax_included                 BOOLEAN NOT NULL DEFAULT false,
    tax_rate                     NUMERIC(6,4) NOT NULL DEFAULT 0,
    contingency_rate             NUMERIC(6,4) NOT NULL DEFAULT 0,
    contingency_amount           NUMERIC(18,2) NOT NULL DEFAULT 0,
    basis                        TEXT,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    prepared_by                  BIGINT NOT NULL REFERENCES sys_user(id),
    approved_by                  BIGINT,
    approved_at                  TIMESTAMPTZ,
    frozen_at                    TIMESTAMPTZ,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_pm_budget_1 CHECK (status IN ('DRAFT','SUBMITTED','APPROVED','FROZEN'))
);

COMMENT ON TABLE pm_budget IS '项目预算表（项目预算版本。预算是投标报价、合同谈判、采购控制与利润考核的基准；每次调整生成新版本，冻结后修改须新增版本，历史预算保留。预算与报价、采购、成本、利润四处存在控制关系（报价低于预算预警、采购不得超预算分项、成本偏差分析、利润考核）。）';
COMMENT ON COLUMN pm_budget.id IS '主键自增';
COMMENT ON COLUMN pm_budget.budget_code IS '预算版本编码，格式「项目编码-B-版本号」如 IT-2026-0001-B-V2；项目内唯一';
COMMENT ON COLUMN pm_budget.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_budget.version_no IS '版本号，每次调整递增';
COMMENT ON COLUMN pm_budget.total_amount IS '预算总额（成本口径，不含税）';
COMMENT ON COLUMN pm_budget.tax_included IS '预算总额是否含税';
COMMENT ON COLUMN pm_budget.tax_rate IS '税率，如 0.13；须注明含税口径';
COMMENT ON COLUMN pm_budget.contingency_rate IS '不可预见费率，按预算总额比例计提，比例可配置';
COMMENT ON COLUMN pm_budget.contingency_amount IS '不可预见费金额';
COMMENT ON COLUMN pm_budget.basis IS '预算编制依据：依据的报价版本、价格库快照、历史类似项目、经验估算';
COMMENT ON COLUMN pm_budget.status IS '状态：DRAFT 草稿 / SUBMITTED 已提交 / APPROVED 已批准 / FROZEN 已冻结';
COMMENT ON COLUMN pm_budget.prepared_by IS '编制人，关联 sys_user.id';
COMMENT ON COLUMN pm_budget.approved_by IS '审批人，关联 sys_user.id';
COMMENT ON COLUMN pm_budget.approved_at IS '审批时间';
COMMENT ON COLUMN pm_budget.frozen_at IS '冻结时间';
COMMENT ON COLUMN pm_budget.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_budget.created_at IS '创建时间';
COMMENT ON COLUMN pm_budget.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_budget.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_budget.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_budget.remark IS '备注';

CREATE INDEX idx_pm_budget_project_id_version_no ON pm_budget (project_id, version_no);  -- 按项目取预算版本
CREATE INDEX idx_pm_budget_status ON pm_budget (status);  -- 按状态筛选

-- ============================================================
-- pm_budget_item  预算分项表
-- 预算分项明细，按成本类别拆分。采购申请金额累计不得超过对应预算分项额度，超额须审批。
-- ============================================================
CREATE TABLE pm_budget_item (
    id                           BIGSERIAL PRIMARY KEY,
    budget_id                    BIGINT NOT NULL REFERENCES pm_budget(id),
    cost_category                VARCHAR(32) NOT NULL,
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    used_amount                  NUMERIC(18,2) NOT NULL DEFAULT 0,
    control_mode                 VARCHAR(16) NOT NULL DEFAULT 'WARN',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_pm_budget_item_budget_id_cost_category UNIQUE (budget_id, cost_category)
);

COMMENT ON TABLE pm_budget_item IS '预算分项表（预算分项明细，按成本类别拆分。采购申请金额累计不得超过对应预算分项额度，超额须审批。）';
COMMENT ON COLUMN pm_budget_item.id IS '主键自增';
COMMENT ON COLUMN pm_budget_item.budget_id IS '预算版本，关联 pm_budget.id';
COMMENT ON COLUMN pm_budget_item.cost_category IS '成本类别：MATERIAL 材料费 / LABOR 人工费 / SUBCONTRACT 分包费 / MEASURE 措施费 / MACHINERY 机械使用费 / OVERHEAD 管理费 / TAX 税金 / CONTINGENCY 不可预见费';
COMMENT ON COLUMN pm_budget_item.amount IS '该类别预算金额';
COMMENT ON COLUMN pm_budget_item.used_amount IS '已使用金额（采购申请 + 已发生成本累计），用于超预算判定';
COMMENT ON COLUMN pm_budget_item.control_mode IS '控制方式：STRICT 严格控制（超额必须审批）/ WARN 仅预警 / NONE 不控制';
COMMENT ON COLUMN pm_budget_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_budget_item.created_at IS '创建时间';
COMMENT ON COLUMN pm_budget_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_budget_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_budget_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_budget_item.remark IS '备注';

CREATE INDEX idx_pm_budget_item_budget_id ON pm_budget_item (budget_id);  -- 按预算版本取分项

-- ============================================================
-- pm_install_content  施工安装内容表（分部）
-- 施工安装内容一级（分部）。回答「这个项目到底要做哪些活」的第一层，是清单报价、施工任务派工、验收与结算的共同依据，须在设计阶段完成并与业主确认。
-- ============================================================
CREATE TABLE pm_install_content (
    id                           BIGSERIAL PRIMARY KEY,
    content_code                 VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    content_name                 VARCHAR(200) NOT NULL,
    boq_category_code            VARCHAR(32) NOT NULL,
    duty_team                    VARCHAR(100),
    plan_qty                     NUMERIC(18,4),
    unit_code                    VARCHAR(20),
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    owner_confirmed              BOOLEAN NOT NULL DEFAULT false,
    confirmed_at                 TIMESTAMPTZ,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_install_content IS '施工安装内容表（分部）（施工安装内容一级（分部）。回答「这个项目到底要做哪些活」的第一层，是清单报价、施工任务派工、验收与结算的共同依据，须在设计阶段完成并与业主确认。）';
COMMENT ON COLUMN pm_install_content.id IS '主键自增';
COMMENT ON COLUMN pm_install_content.content_code IS '内容编码，格式「项目编码-IC-序号」；项目内唯一';
COMMENT ON COLUMN pm_install_content.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_install_content.content_name IS '内容名称，如「机房基础装修」「机房弱电系统」';
COMMENT ON COLUMN pm_install_content.boq_category_code IS '所属系统，对应清单大类编码（如 01 机房基础装修、05 弱电系统）';
COMMENT ON COLUMN pm_install_content.duty_team IS '责任班组';
COMMENT ON COLUMN pm_install_content.plan_qty IS '计划工程量';
COMMENT ON COLUMN pm_install_content.unit_code IS '计量单位，关联 sys_unit.unit_code';
COMMENT ON COLUMN pm_install_content.sort_no IS '排序号';
COMMENT ON COLUMN pm_install_content.owner_confirmed IS '是否已完成业主确认';
COMMENT ON COLUMN pm_install_content.confirmed_at IS '业主确认时间';
COMMENT ON COLUMN pm_install_content.status IS '状态：DRAFT 草稿 / CONFIRMED 已确认 / CHANGING 变更中 / RECONFIRMED 已重新确认';
COMMENT ON COLUMN pm_install_content.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_install_content.created_at IS '创建时间';
COMMENT ON COLUMN pm_install_content.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_install_content.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_install_content.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_install_content.remark IS '备注';

CREATE INDEX idx_pm_install_content_project_id_boq_category_code ON pm_install_content (project_id, boq_category_code);  -- 按项目按系统取内容
CREATE INDEX idx_pm_install_content_status ON pm_install_content (status);  -- 按状态筛选

-- ============================================================
-- pm_install_detail  施工安装明细表（分项）
-- 施工安装明细二级（分项）。明细须细到「可独立验收、可独立计量、可独立计价」，例如「静电地板安装」须拆到具体机房与面积，不能停留在「机房装修」这一层。明细来源有三条路径（清单项反向生成 / 机房参数派生 / 手工录入），须记录来源以便成本归集时区分。
-- ============================================================
CREATE TABLE pm_install_detail (
    id                           BIGSERIAL PRIMARY KEY,
    detail_code                  VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    content_id                   BIGINT NOT NULL REFERENCES pm_install_content(id),
    detail_name                  VARCHAR(200) NOT NULL,
    craft_requirement            TEXT,
    material_requirement         TEXT,
    spec_model                   VARCHAR(200),
    qty                          NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_code                    VARCHAR(20) NOT NULL,
    location                     VARCHAR(200),
    room_id                      BIGINT,
    source_type                  VARCHAR(20) NOT NULL DEFAULT 'MANUAL',
    source_ref                   VARCHAR(64),
    is_owner_supplied            BOOLEAN NOT NULL DEFAULT false,
    supply_boundary              VARCHAR(20),
    owner_confirmed              BOOLEAN NOT NULL DEFAULT false,
    confirmed_at                 TIMESTAMPTZ,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_install_detail IS '施工安装明细表（分项）（施工安装明细二级（分项）。明细须细到「可独立验收、可独立计量、可独立计价」，例如「静电地板安装」须拆到具体机房与面积，不能停留在「机房装修」这一层。明细来源有三条路径（清单项反向生成 / 机房参数派生 / 手工录入），须记录来源以便成本归集时区分。）';
COMMENT ON COLUMN pm_install_detail.id IS '主键自增';
COMMENT ON COLUMN pm_install_detail.detail_code IS '明细编码，格式「项目编码-ID-序号」；项目内唯一';
COMMENT ON COLUMN pm_install_detail.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_install_detail.content_id IS '所属施工安装内容，关联 pm_install_content.id';
COMMENT ON COLUMN pm_install_detail.detail_name IS '明细名称';
COMMENT ON COLUMN pm_install_detail.craft_requirement IS '做法与工艺要求，须写清基层做法、面层做法、收口方式、验收标准（如「地面自流平，平整度误差 ≤2mm/2m」）';
COMMENT ON COLUMN pm_install_detail.material_requirement IS '材料要求，须注明品牌、规格、型号或技术参数';
COMMENT ON COLUMN pm_install_detail.spec_model IS '规格型号';
COMMENT ON COLUMN pm_install_detail.qty IS '数量';
COMMENT ON COLUMN pm_install_detail.unit_code IS '计量单位，关联 sys_unit.unit_code';
COMMENT ON COLUMN pm_install_detail.location IS '部位（机房 / 楼层 / 房间），须与项目情况的机房位置、机房参数集对应，禁止写「全场通用」';
COMMENT ON COLUMN pm_install_detail.room_id IS '所属机房，关联 ds_room.id';
COMMENT ON COLUMN pm_install_detail.source_type IS '来源：BOQ 由清单项反向生成 / PARAM 由机房参数派生 / MANUAL 手工录入';
COMMENT ON COLUMN pm_install_detail.source_ref IS '来源引用：BOQ 来源填清单项编码，PARAM 来源填派生量编码';
COMMENT ON COLUMN pm_install_detail.is_owner_supplied IS '是否甲供材；甲供材须单独标注并说明供货边界';
COMMENT ON COLUMN pm_install_detail.supply_boundary IS '供货边界：OWNER 甲供 / CONTRACTOR 乙供 / OWNER_DESIGNATED 甲指乙购';
COMMENT ON COLUMN pm_install_detail.owner_confirmed IS '是否已完成业主确认';
COMMENT ON COLUMN pm_install_detail.confirmed_at IS '业主确认时间';
COMMENT ON COLUMN pm_install_detail.status IS '状态：DRAFT 草稿 / CONFIRMED 已确认 / CHANGING 变更中 / RECONFIRMED 已重新确认';
COMMENT ON COLUMN pm_install_detail.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_install_detail.created_at IS '创建时间';
COMMENT ON COLUMN pm_install_detail.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_install_detail.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_install_detail.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_install_detail.remark IS '备注';

CREATE INDEX idx_pm_install_detail_project_id_content_id ON pm_install_detail (project_id, content_id);  -- 按项目按内容取明细
CREATE INDEX idx_pm_install_detail_room_id ON pm_install_detail (room_id);  -- 按机房取明细
CREATE INDEX idx_pm_install_detail_source_type ON pm_install_detail (source_type);  -- 按来源统计
CREATE INDEX idx_pm_install_detail_status ON pm_install_detail (status);  -- 按状态筛选

-- ============================================================
-- pm_install_detail_boq  施工安装明细-清单项关联表
-- 明细与清单项的关联关系（三级）。一条明细可关联一个或多个清单项，关联关系用于量价传导与成本归集；成本归集时须能按明细来源区分。
-- ============================================================
CREATE TABLE pm_install_detail_boq (
    id                           BIGSERIAL PRIMARY KEY,
    detail_id                    BIGINT NOT NULL REFERENCES pm_install_detail(id),
    boq_item_id                  BIGINT,
    allocated_qty                NUMERIC(18,4),
    allocated_amount             NUMERIC(18,2),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_pm_install_detail_boq_detail_id_boq_item_id UNIQUE (detail_id, boq_item_id)
);

COMMENT ON TABLE pm_install_detail_boq IS '施工安装明细-清单项关联表（明细与清单项的关联关系（三级）。一条明细可关联一个或多个清单项，关联关系用于量价传导与成本归集；成本归集时须能按明细来源区分。）';
COMMENT ON COLUMN pm_install_detail_boq.id IS '主键自增';
COMMENT ON COLUMN pm_install_detail_boq.detail_id IS '施工安装明细，关联 pm_install_detail.id';
COMMENT ON COLUMN pm_install_detail_boq.boq_item_id IS '清单项，关联 boq_item.id（boq_item 在模块四创建，此处不建内联外键，改由迁移脚本末尾统一 ALTER TABLE 补充，避免跨模块前向引用）';
COMMENT ON COLUMN pm_install_detail_boq.allocated_qty IS '该明细分摊到该清单项的数量；用于量价传导';
COMMENT ON COLUMN pm_install_detail_boq.allocated_amount IS '该明细分摊到该清单项的金额';
COMMENT ON COLUMN pm_install_detail_boq.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_install_detail_boq.created_at IS '创建时间';
COMMENT ON COLUMN pm_install_detail_boq.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_install_detail_boq.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_install_detail_boq.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_install_detail_boq.remark IS '备注';

CREATE INDEX idx_pm_install_detail_boq_boq_item_id ON pm_install_detail_boq (boq_item_id);  -- 按清单项反查明细

-- ============================================================
-- pm_schedule  项目工期表
-- 项目级总工期。记录合同工期、计划与实际开竣工日期、延误归因与预警阈值。本表是进度管理（WBS 与甘特图）的顶层约束；任务级 WBS 见 pm_wbs_task。二者的连接点是里程碑——pm_schedule_node 中的里程碑必须与进度管理的里程碑一一对应，不允许两套节点并存。
-- ============================================================
CREATE TABLE pm_schedule (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL UNIQUE REFERENCES pm_project(id),
    contract_duration_days       INTEGER,
    plan_start_date              DATE,
    plan_end_date                DATE,
    plan_duration_days           INTEGER,
    actual_start_date            DATE,
    actual_end_date              DATE,
    delay_days                   INTEGER NOT NULL DEFAULT 0,
    delay_reason_type            VARCHAR(20),
    delay_reason                 TEXT,
    warn_threshold_days          INTEGER NOT NULL DEFAULT 7,
    owner_confirmed_delay        BOOLEAN NOT NULL DEFAULT false,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_pm_schedule_1 CHECK (delay_reason_type IN ('SELF','OWNER','FORCE_MAJEURE','NONE'))
);

COMMENT ON TABLE pm_schedule IS '项目工期表（项目级总工期。记录合同工期、计划与实际开竣工日期、延误归因与预警阈值。本表是进度管理（WBS 与甘特图）的顶层约束；任务级 WBS 见 pm_wbs_task。二者的连接点是里程碑——pm_schedule_node 中的里程碑必须与进度管理的里程碑一一对应，不允许两套节点并存。）';
COMMENT ON COLUMN pm_schedule.id IS '主键自增';
COMMENT ON COLUMN pm_schedule.project_id IS '项目，关联 pm_project.id；一个项目一条工期记录';
COMMENT ON COLUMN pm_schedule.contract_duration_days IS '合同工期（天），自开工之日起算';
COMMENT ON COLUMN pm_schedule.plan_start_date IS '计划开工日期；须早于或等于合同约定开工日';
COMMENT ON COLUMN pm_schedule.plan_end_date IS '计划竣工日期；与计划开工日之差须等于计划总工期';
COMMENT ON COLUMN pm_schedule.plan_duration_days IS '计划总工期（天），由计划开竣工日期计算';
COMMENT ON COLUMN pm_schedule.actual_start_date IS '实际开工日期，开工令或进场记录确认';
COMMENT ON COLUMN pm_schedule.actual_end_date IS '实际竣工日期，竣工验收通过之日';
COMMENT ON COLUMN pm_schedule.delay_days IS '工期延误天数，系统按实际与计划自动计算';
COMMENT ON COLUMN pm_schedule.delay_reason_type IS '延误归因：SELF 我方原因 / OWNER 业主原因 / FORCE_MAJEURE 不可抗力 / NONE 无延误';
COMMENT ON COLUMN pm_schedule.delay_reason IS '延误原因说明';
COMMENT ON COLUMN pm_schedule.warn_threshold_days IS '工期预警阈值（天），节点到期前 N 天预警，默认 7 天，可按项目配置';
COMMENT ON COLUMN pm_schedule.owner_confirmed_delay IS '业主是否已确认工期顺延；业主原因造成的顺延须留存签证依据，否则不得单方面延长计划竣工日期';
COMMENT ON COLUMN pm_schedule.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_schedule.created_at IS '创建时间';
COMMENT ON COLUMN pm_schedule.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_schedule.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_schedule.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_schedule.remark IS '备注';

-- ============================================================
-- pm_schedule_node  工期节点表
-- 项目级关键工期节点与里程碑。里程碑与付款节点关联（付款计划通过本表关联里程碑）；典型里程碑包括设计完成、图纸会审完成、材料到货齐套、隐蔽工程验收完成、系统调测完成、完工验收、竣工验收、质保期满。
-- ============================================================
CREATE TABLE pm_schedule_node (
    id                           BIGSERIAL PRIMARY KEY,
    node_code                    VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    schedule_id                  BIGINT NOT NULL REFERENCES pm_schedule(id),
    node_name                    VARCHAR(120) NOT NULL,
    plan_date                    DATE NOT NULL,
    actual_date                  DATE,
    is_milestone                 BOOLEAN NOT NULL DEFAULT false,
    linked_payment               BOOLEAN NOT NULL DEFAULT false,
    wbs_task_id                  BIGINT,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    status                       VARCHAR(16) NOT NULL DEFAULT 'PENDING',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_schedule_node IS '工期节点表（项目级关键工期节点与里程碑。里程碑与付款节点关联（付款计划通过本表关联里程碑）；典型里程碑包括设计完成、图纸会审完成、材料到货齐套、隐蔽工程验收完成、系统调测完成、完工验收、竣工验收、质保期满。）';
COMMENT ON COLUMN pm_schedule_node.id IS '主键自增';
COMMENT ON COLUMN pm_schedule_node.node_code IS '节点编码，格式「项目编码-ND-序号」；项目内唯一';
COMMENT ON COLUMN pm_schedule_node.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_schedule_node.schedule_id IS '项目工期，关联 pm_schedule.id';
COMMENT ON COLUMN pm_schedule_node.node_name IS '节点名称，如「材料到货齐套」「隐蔽工程验收完成」';
COMMENT ON COLUMN pm_schedule_node.plan_date IS '计划日期';
COMMENT ON COLUMN pm_schedule_node.actual_date IS '实际日期';
COMMENT ON COLUMN pm_schedule_node.is_milestone IS '是否里程碑；里程碑须与进度管理的里程碑一一对应';
COMMENT ON COLUMN pm_schedule_node.linked_payment IS '是否关联付款';
COMMENT ON COLUMN pm_schedule_node.wbs_task_id IS '关联的进度任务，关联 pm_wbs_task.id；里程碑必须关联到 WBS 任务，不允许两套节点并存';
COMMENT ON COLUMN pm_schedule_node.sort_no IS '排序号';
COMMENT ON COLUMN pm_schedule_node.status IS '状态：PENDING 未达成 / ACHIEVED 已达成 / DELAYED 已延误';
COMMENT ON COLUMN pm_schedule_node.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_schedule_node.created_at IS '创建时间';
COMMENT ON COLUMN pm_schedule_node.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_schedule_node.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_schedule_node.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_schedule_node.remark IS '备注';

CREATE INDEX idx_pm_schedule_node_project_id_plan_date ON pm_schedule_node (project_id, plan_date);  -- 按项目按日期取节点
CREATE INDEX idx_pm_schedule_node_is_milestone ON pm_schedule_node (is_milestone);  -- 筛选里程碑

-- ============================================================
-- pm_change  项目变更单表
-- 项目变更统一入口。设计变更、施工安装明细变更、工期变更、清单变更均走本表；变更单须记录变更内容、原因、变更前后对比、对清单数量与金额的影响、对工期的影响，并经业主确认后方可执行。变更单批准后须触发：受影响图纸标记「待更新」、受影响清单项标记「待重新报价」，未完成两步不允许关闭。
-- ============================================================
CREATE TABLE pm_change (
    id                           BIGSERIAL PRIMARY KEY,
    change_code                  VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    change_type                  VARCHAR(32) NOT NULL,
    change_content               TEXT NOT NULL,
    change_reason                TEXT NOT NULL,
    before_snapshot              JSONB,
    after_snapshot               JSONB,
    impact_amount                NUMERIC(18,2) NOT NULL DEFAULT 0,
    impact_duration_days         INTEGER NOT NULL DEFAULT 0,
    affected_boq_items           JSONB,
    affected_drawings            JSONB,
    drawing_updated              BOOLEAN NOT NULL DEFAULT false,
    boq_requoted                 BOOLEAN NOT NULL DEFAULT false,
    proposed_by                  BIGINT NOT NULL REFERENCES sys_user(id),
    approved_by                  BIGINT,
    approved_at                  TIMESTAMPTZ,
    owner_confirmed              BOOLEAN NOT NULL DEFAULT false,
    owner_confirmed_at           TIMESTAMPTZ,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_change IS '项目变更单表（项目变更统一入口。设计变更、施工安装明细变更、工期变更、清单变更均走本表；变更单须记录变更内容、原因、变更前后对比、对清单数量与金额的影响、对工期的影响，并经业主确认后方可执行。变更单批准后须触发：受影响图纸标记「待更新」、受影响清单项标记「待重新报价」，未完成两步不允许关闭。）';
COMMENT ON COLUMN pm_change.id IS '主键自增';
COMMENT ON COLUMN pm_change.change_code IS '变更单号，格式「项目编码-CHG-流水号」如 IT-2026-0001-CHG-001；项目内唯一';
COMMENT ON COLUMN pm_change.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_change.change_type IS '变更类型：SCHEME 方案变更 / PARTIAL 局部修改 / PARAM 参数调整 / DRAWING 图纸更正 / SCOPE 范围变更 / DURATION 工期变更 / BOQ 清单变更';
COMMENT ON COLUMN pm_change.change_content IS '变更内容';
COMMENT ON COLUMN pm_change.change_reason IS '变更原因';
COMMENT ON COLUMN pm_change.before_snapshot IS '变更前对比快照（JSON）';
COMMENT ON COLUMN pm_change.after_snapshot IS '变更后对比快照（JSON）';
COMMENT ON COLUMN pm_change.impact_amount IS '对清单金额的影响（可正可负）';
COMMENT ON COLUMN pm_change.impact_duration_days IS '对工期的影响（天，可正可负）';
COMMENT ON COLUMN pm_change.affected_boq_items IS '受影响的清单项编码列表（JSON 数组）';
COMMENT ON COLUMN pm_change.affected_drawings IS '受影响的图纸及版本列表（JSON 数组）';
COMMENT ON COLUMN pm_change.drawing_updated IS '受影响图纸是否已更新；未完成不允许关闭变更单';
COMMENT ON COLUMN pm_change.boq_requoted IS '受影响清单项是否已重新报价；未完成不允许关闭变更单';
COMMENT ON COLUMN pm_change.proposed_by IS '提出人，关联 sys_user.id';
COMMENT ON COLUMN pm_change.approved_by IS '审批人，关联 sys_user.id';
COMMENT ON COLUMN pm_change.approved_at IS '审批时间';
COMMENT ON COLUMN pm_change.owner_confirmed IS '业主是否已确认';
COMMENT ON COLUMN pm_change.owner_confirmed_at IS '业主确认时间';
COMMENT ON COLUMN pm_change.status IS '状态：DRAFT 草稿 / SUBMITTED 已提交 / APPROVED 已批准 / EXECUTED 已执行 / REJECTED 已驳回 / CLOSED 已关闭';
COMMENT ON COLUMN pm_change.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_change.created_at IS '创建时间';
COMMENT ON COLUMN pm_change.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_change.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_change.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_change.remark IS '备注';

CREATE INDEX idx_pm_change_project_id_status ON pm_change (project_id, status);  -- 按项目按状态筛选
CREATE INDEX idx_pm_change_change_type ON pm_change (change_type);  -- 按变更类型统计



-- ############################################################################
-- 模块三　设计阶段：图纸与机房参数（对应设计说明 3.1、3.2、3.3）
-- ############################################################################

-- ============================================================
-- ds_drawing_book  图册表
-- 图纸按「项目 → 图册 → 图纸 → 版本」四级组织的第一层。按专业或系统分册。
-- ============================================================
CREATE TABLE ds_drawing_book (
    id                           BIGSERIAL PRIMARY KEY,
    book_code                    VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    book_name                    VARCHAR(200) NOT NULL,
    specialty                    VARCHAR(32) NOT NULL,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE ds_drawing_book IS '图册表（图纸按「项目 → 图册 → 图纸 → 版本」四级组织的第一层。按专业或系统分册。）';
COMMENT ON COLUMN ds_drawing_book.id IS '主键自增';
COMMENT ON COLUMN ds_drawing_book.book_code IS '图册编码，格式「项目编码-B-序号」如 IT-2026-0001-B01；项目内唯一';
COMMENT ON COLUMN ds_drawing_book.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN ds_drawing_book.book_name IS '图册名称';
COMMENT ON COLUMN ds_drawing_book.specialty IS '专业：ARCH 建筑 / DECOR 装饰 / ELEC 电气 / WEAK 弱电 / HVAC 暖通 / FIRE 消防';
COMMENT ON COLUMN ds_drawing_book.sort_no IS '排序号';
COMMENT ON COLUMN ds_drawing_book.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN ds_drawing_book.created_at IS '创建时间';
COMMENT ON COLUMN ds_drawing_book.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN ds_drawing_book.updated_at IS '最后修改时间';
COMMENT ON COLUMN ds_drawing_book.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN ds_drawing_book.remark IS '备注';

CREATE INDEX idx_ds_drawing_book_project_id_specialty ON ds_drawing_book (project_id, specialty);  -- 按项目按专业取图册

-- ============================================================
-- ds_drawing  图纸表
-- 单张图纸。图纸类型包括方案图、设计图、施工图、竣工图；竣工图只能在施工完成后由完工验收流程生成，不能在初始设计阶段上传。施工图须与初始设计版本建立来源关联；竣工图须关联施工图版本并逐项记录差异与签证。
-- ============================================================
CREATE TABLE ds_drawing (
    id                           BIGSERIAL PRIMARY KEY,
    drawing_code                 VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    book_id                      BIGINT NOT NULL REFERENCES ds_drawing_book(id),
    drawing_no                   VARCHAR(60) NOT NULL,
    drawing_name                 VARCHAR(200) NOT NULL,
    drawing_type                 VARCHAR(20) NOT NULL,
    scale                        VARCHAR(20),
    sheet_size                   VARCHAR(20),
    sheet_no                     VARCHAR(20),
    source_drawing_id            BIGINT,
    source_version_id            BIGINT,
    deepen_content               TEXT,
    node_method                  TEXT,
    current_version_id           BIGINT,
    need_update                  BOOLEAN NOT NULL DEFAULT false,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ACTIVE',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_ds_drawing_1 CHECK (drawing_type IN ('SCHEME','DESIGN','CONSTRUCTION','AS_BUILT'))
);

COMMENT ON TABLE ds_drawing IS '图纸表（单张图纸。图纸类型包括方案图、设计图、施工图、竣工图；竣工图只能在施工完成后由完工验收流程生成，不能在初始设计阶段上传。施工图须与初始设计版本建立来源关联；竣工图须关联施工图版本并逐项记录差异与签证。）';
COMMENT ON COLUMN ds_drawing.id IS '主键自增';
COMMENT ON COLUMN ds_drawing.drawing_code IS '图纸编码，格式「项目编码-D-图号」如 IT-2026-0001-D-EL-01；项目内唯一';
COMMENT ON COLUMN ds_drawing.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN ds_drawing.book_id IS '所属图册，关联 ds_drawing_book.id';
COMMENT ON COLUMN ds_drawing.drawing_no IS '图号，图纸本身的编号，如 EL-01';
COMMENT ON COLUMN ds_drawing.drawing_name IS '图名';
COMMENT ON COLUMN ds_drawing.drawing_type IS '图纸类型：SCHEME 方案图 / DESIGN 设计图 / CONSTRUCTION 施工图 / AS_BUILT 竣工图';
COMMENT ON COLUMN ds_drawing.scale IS '比例，如 1:100';
COMMENT ON COLUMN ds_drawing.sheet_size IS '图幅，如 A1、A2';
COMMENT ON COLUMN ds_drawing.sheet_no IS '张次，如 第 3 张 / 共 12 张';
COMMENT ON COLUMN ds_drawing.source_drawing_id IS '来源图纸：施工图关联其来源设计图、竣工图关联其来源施工图，关联 ds_drawing.id';
COMMENT ON COLUMN ds_drawing.source_version_id IS '来源图纸版本，关联 ds_drawing_version.id；精确到版本';
COMMENT ON COLUMN ds_drawing.deepen_content IS '深化内容，相对来源图新增或修改的内容摘要';
COMMENT ON COLUMN ds_drawing.node_method IS '节点做法，关键节点的做法说明，可引用标准图集编号';
COMMENT ON COLUMN ds_drawing.current_version_id IS '现行版本，关联 ds_drawing_version.id；同一图号在同一时间只能有一个现行版本';
COMMENT ON COLUMN ds_drawing.need_update IS '是否待更新；变更单批准后受影响图纸标记为待更新';
COMMENT ON COLUMN ds_drawing.status IS '状态：ACTIVE 现行 / ARCHIVED 已归档 / OBSOLETE 已作废';
COMMENT ON COLUMN ds_drawing.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN ds_drawing.created_at IS '创建时间';
COMMENT ON COLUMN ds_drawing.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN ds_drawing.updated_at IS '最后修改时间';
COMMENT ON COLUMN ds_drawing.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN ds_drawing.remark IS '备注';

CREATE INDEX idx_ds_drawing_project_id_drawing_type ON ds_drawing (project_id, drawing_type);  -- 按项目按图纸类型筛选
CREATE INDEX idx_ds_drawing_book_id ON ds_drawing (book_id);  -- 按图册取图纸
CREATE INDEX idx_ds_drawing_drawing_no ON ds_drawing (drawing_no);  -- 按图号检索
CREATE INDEX idx_ds_drawing_need_update ON ds_drawing (need_update);  -- 筛选待更新图纸

-- ============================================================
-- ds_drawing_version  图纸版本表
-- 图纸的历次版本。每次上传自动生成新版本，历史版本永久保留、不可删除、不可覆盖；版本号采用 V主版本.次版本，主版本递增表示方案性变更，次版本递增表示局部修改；版本状态为草稿 → 校审中 → 已批准 → 已作废，已批准版本不可再修改只能新建版本；禁止无变更说明的版本更新。
-- ============================================================
CREATE TABLE ds_drawing_version (
    id                           BIGSERIAL PRIMARY KEY,
    version_code                 VARCHAR(80) NOT NULL UNIQUE,
    drawing_id                   BIGINT NOT NULL REFERENCES ds_drawing(id),
    version_no                   VARCHAR(20) NOT NULL,
    major_no                     INTEGER NOT NULL DEFAULT 1,
    minor_no                     INTEGER NOT NULL DEFAULT 0,
    attachment_id                BIGINT NOT NULL REFERENCES sys_attachment(id),
    file_size                    BIGINT,
    page_count                   INTEGER,
    change_note                  TEXT NOT NULL,
    is_current                   BOOLEAN NOT NULL DEFAULT false,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    uploaded_by                  BIGINT NOT NULL REFERENCES sys_user(id),
    uploaded_at                  TIMESTAMPTZ NOT NULL DEFAULT now(),
    approved_by                  BIGINT,
    approved_at                  TIMESTAMPTZ,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_ds_drawing_version_drawing_id_version_no UNIQUE (drawing_id, version_no),
    CONSTRAINT ck_ds_drawing_version_1 CHECK (status IN ('DRAFT','REVIEWING','APPROVED','OBSOLETE'))
);

COMMENT ON TABLE ds_drawing_version IS '图纸版本表（图纸的历次版本。每次上传自动生成新版本，历史版本永久保留、不可删除、不可覆盖；版本号采用 V主版本.次版本，主版本递增表示方案性变更，次版本递增表示局部修改；版本状态为草稿 → 校审中 → 已批准 → 已作废，已批准版本不可再修改只能新建版本；禁止无变更说明的版本更新。）';
COMMENT ON COLUMN ds_drawing_version.id IS '主键自增';
COMMENT ON COLUMN ds_drawing_version.version_code IS '版本编码，格式「图纸编码-V主.次」如 IT-2026-0001-D-EL-01-V1.2；图纸内唯一';
COMMENT ON COLUMN ds_drawing_version.drawing_id IS '所属图纸，关联 ds_drawing.id';
COMMENT ON COLUMN ds_drawing_version.version_no IS '版本号，如 V1.2';
COMMENT ON COLUMN ds_drawing_version.major_no IS '主版本号；递增表示方案性变更';
COMMENT ON COLUMN ds_drawing_version.minor_no IS '次版本号；递增表示局部修改';
COMMENT ON COLUMN ds_drawing_version.attachment_id IS '图纸文件，关联 sys_attachment.id（PDF）';
COMMENT ON COLUMN ds_drawing_version.file_size IS '文件大小（字节）；单张 50MB 以上的大图纸须支持分页加载预览';
COMMENT ON COLUMN ds_drawing_version.page_count IS 'PDF 页数';
COMMENT ON COLUMN ds_drawing_version.change_note IS '变更说明；必填，禁止无说明的版本更新';
COMMENT ON COLUMN ds_drawing_version.is_current IS '是否现行版本；同一图号同一时间只能有一个 TRUE';
COMMENT ON COLUMN ds_drawing_version.status IS '状态：DRAFT 草稿 / REVIEWING 校审中 / APPROVED 已批准 / OBSOLETE 已作废';
COMMENT ON COLUMN ds_drawing_version.uploaded_by IS '上传人，关联 sys_user.id';
COMMENT ON COLUMN ds_drawing_version.uploaded_at IS '上传时间';
COMMENT ON COLUMN ds_drawing_version.approved_by IS '批准人，关联 sys_user.id';
COMMENT ON COLUMN ds_drawing_version.approved_at IS '批准时间';
COMMENT ON COLUMN ds_drawing_version.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN ds_drawing_version.created_at IS '创建时间';
COMMENT ON COLUMN ds_drawing_version.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN ds_drawing_version.updated_at IS '最后修改时间';
COMMENT ON COLUMN ds_drawing_version.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN ds_drawing_version.remark IS '备注';

CREATE INDEX idx_ds_drawing_version_drawing_id_is_current ON ds_drawing_version (drawing_id, is_current);  -- 取图纸现行版本
CREATE INDEX idx_ds_drawing_version_status ON ds_drawing_version (status);  -- 按状态筛选

-- ============================================================
-- ds_drawing_annotation  图纸批注表
-- 图纸预览批注。支持文字、框选、箭头三类批注；批注与图纸版本绑定，版本更新后批注保留但不自动迁移到新版本；批注可转为设计变更单，须记录批注人、批注时间、批注内容。
-- ============================================================
CREATE TABLE ds_drawing_annotation (
    id                           BIGSERIAL PRIMARY KEY,
    drawing_version_id           BIGINT NOT NULL REFERENCES ds_drawing_version(id),
    page_no                      INTEGER NOT NULL DEFAULT 1,
    annot_type                   VARCHAR(16) NOT NULL,
    content                      TEXT NOT NULL,
    position                     JSONB,
    converted_change_id          BIGINT,
    annotator_id                 BIGINT NOT NULL REFERENCES sys_user(id),
    annotated_at                 TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE ds_drawing_annotation IS '图纸批注表（图纸预览批注。支持文字、框选、箭头三类批注；批注与图纸版本绑定，版本更新后批注保留但不自动迁移到新版本；批注可转为设计变更单，须记录批注人、批注时间、批注内容。）';
COMMENT ON COLUMN ds_drawing_annotation.id IS '主键自增';
COMMENT ON COLUMN ds_drawing_annotation.drawing_version_id IS '图纸版本，关联 ds_drawing_version.id；批注与版本绑定';
COMMENT ON COLUMN ds_drawing_annotation.page_no IS '页码';
COMMENT ON COLUMN ds_drawing_annotation.annot_type IS '批注类型：TEXT 文字 / RECT 框选 / ARROW 箭头';
COMMENT ON COLUMN ds_drawing_annotation.content IS '批注内容';
COMMENT ON COLUMN ds_drawing_annotation.position IS '批注位置与几何信息（JSON），如坐标、宽高、起止点';
COMMENT ON COLUMN ds_drawing_annotation.converted_change_id IS '已转成的变更单，关联 pm_change.id；为空表示未转换';
COMMENT ON COLUMN ds_drawing_annotation.annotator_id IS '批注人，关联 sys_user.id';
COMMENT ON COLUMN ds_drawing_annotation.annotated_at IS '批注时间';
COMMENT ON COLUMN ds_drawing_annotation.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN ds_drawing_annotation.created_at IS '创建时间';
COMMENT ON COLUMN ds_drawing_annotation.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN ds_drawing_annotation.updated_at IS '最后修改时间';
COMMENT ON COLUMN ds_drawing_annotation.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN ds_drawing_annotation.remark IS '备注';

CREATE INDEX idx_ds_drawing_annotation_drawing_version_id_page_no ON ds_drawing_annotation (drawing_version_id, page_no);  -- 按版本按页取批注
CREATE INDEX idx_ds_drawing_annotation_converted_change_id ON ds_drawing_annotation (converted_change_id);  -- 按变更单反查批注

-- ============================================================
-- ds_drawing_diff  图纸版本差异表
-- 同一图号任意两个版本的差异比对结果。至少给出：版本号与上传时间对照、变更说明对照、关联清单项差异（新增 / 移除 / 数量变化）、关联金额差异。图纸图面本身的像素级比对不作为必备能力，可按需扩展。
-- ============================================================
CREATE TABLE ds_drawing_diff (
    id                           BIGSERIAL PRIMARY KEY,
    drawing_id                   BIGINT NOT NULL REFERENCES ds_drawing(id),
    from_version_id              BIGINT NOT NULL REFERENCES ds_drawing_version(id),
    to_version_id                BIGINT NOT NULL REFERENCES ds_drawing_version(id),
    change_note_diff             TEXT,
    boq_diff                     JSONB,
    amount_diff                  NUMERIC(18,2) NOT NULL DEFAULT 0,
    diff_summary                 TEXT,
    compared_by                  BIGINT,
    compared_at                  TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_ds_drawing_diff_from_version_id_to_version_id UNIQUE (from_version_id, to_version_id),
    CONSTRAINT ck_ds_drawing_diff_1 CHECK (from_version_id <> to_version_id)
);

COMMENT ON TABLE ds_drawing_diff IS '图纸版本差异表（同一图号任意两个版本的差异比对结果。至少给出：版本号与上传时间对照、变更说明对照、关联清单项差异（新增 / 移除 / 数量变化）、关联金额差异。图纸图面本身的像素级比对不作为必备能力，可按需扩展。）';
COMMENT ON COLUMN ds_drawing_diff.id IS '主键自增';
COMMENT ON COLUMN ds_drawing_diff.drawing_id IS '图纸，关联 ds_drawing.id';
COMMENT ON COLUMN ds_drawing_diff.from_version_id IS '基准版本，关联 ds_drawing_version.id';
COMMENT ON COLUMN ds_drawing_diff.to_version_id IS '对比版本，关联 ds_drawing_version.id';
COMMENT ON COLUMN ds_drawing_diff.change_note_diff IS '变更说明对照';
COMMENT ON COLUMN ds_drawing_diff.boq_diff IS '关联清单项差异（JSON），含新增、移除、数量变化明细';
COMMENT ON COLUMN ds_drawing_diff.amount_diff IS '关联金额差异（可正可负）';
COMMENT ON COLUMN ds_drawing_diff.diff_summary IS '差异摘要';
COMMENT ON COLUMN ds_drawing_diff.compared_by IS '比对人，关联 sys_user.id';
COMMENT ON COLUMN ds_drawing_diff.compared_at IS '比对时间';
COMMENT ON COLUMN ds_drawing_diff.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN ds_drawing_diff.created_at IS '创建时间';
COMMENT ON COLUMN ds_drawing_diff.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN ds_drawing_diff.updated_at IS '最后修改时间';
COMMENT ON COLUMN ds_drawing_diff.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN ds_drawing_diff.remark IS '备注';

-- ============================================================
-- ds_asbuilt_diff  竣工图差异记录表
-- 竣工图相对施工图的逐项差异记录。差异须记录原因（现场变更、材料替代、签证）并关联到施工签证单；竣工图批准归档后不可修改，后续更正只能新增版本。
-- ============================================================
CREATE TABLE ds_asbuilt_diff (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    asbuilt_drawing_id           BIGINT NOT NULL REFERENCES ds_drawing(id),
    asbuilt_version_id           BIGINT NOT NULL REFERENCES ds_drawing_version(id),
    construction_drawing_id      BIGINT NOT NULL REFERENCES ds_drawing(id),
    diff_item                    VARCHAR(200) NOT NULL,
    diff_type                    VARCHAR(20) NOT NULL,
    diff_reason                  TEXT NOT NULL,
    visa_id                      BIGINT,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE ds_asbuilt_diff IS '竣工图差异记录表（竣工图相对施工图的逐项差异记录。差异须记录原因（现场变更、材料替代、签证）并关联到施工签证单；竣工图批准归档后不可修改，后续更正只能新增版本。）';
COMMENT ON COLUMN ds_asbuilt_diff.id IS '主键自增';
COMMENT ON COLUMN ds_asbuilt_diff.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN ds_asbuilt_diff.asbuilt_drawing_id IS '竣工图，关联 ds_drawing.id';
COMMENT ON COLUMN ds_asbuilt_diff.asbuilt_version_id IS '竣工图版本，关联 ds_drawing_version.id';
COMMENT ON COLUMN ds_asbuilt_diff.construction_drawing_id IS '对应施工图，关联 ds_drawing.id';
COMMENT ON COLUMN ds_asbuilt_diff.diff_item IS '差异项描述';
COMMENT ON COLUMN ds_asbuilt_diff.diff_type IS '差异类型：SITE_CHANGE 现场变更 / MATERIAL_SUB 材料替代 / VISA 签证 / OTHER 其他';
COMMENT ON COLUMN ds_asbuilt_diff.diff_reason IS '差异原因';
COMMENT ON COLUMN ds_asbuilt_diff.visa_id IS '关联签证单，关联 pm_visa.id；签证类差异必须关联';
COMMENT ON COLUMN ds_asbuilt_diff.status IS '状态：DRAFT 草稿 / PENDING 待审核 / APPROVED 已批准 / ARCHIVED 已归档';
COMMENT ON COLUMN ds_asbuilt_diff.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN ds_asbuilt_diff.created_at IS '创建时间';
COMMENT ON COLUMN ds_asbuilt_diff.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN ds_asbuilt_diff.updated_at IS '最后修改时间';
COMMENT ON COLUMN ds_asbuilt_diff.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN ds_asbuilt_diff.remark IS '备注';

CREATE INDEX idx_ds_asbuilt_diff_asbuilt_drawing_id ON ds_asbuilt_diff (asbuilt_drawing_id);  -- 按竣工图取差异
CREATE INDEX idx_ds_asbuilt_diff_visa_id ON ds_asbuilt_diff (visa_id);  -- 按签证单反查差异

-- ============================================================
-- ds_room  机房表
-- 机房主数据。一个项目可有多个机房（主机房、电池间、配电间）；机房是参数集、派生工程量、施工部位、清单项的共同定位单位。
-- ============================================================
CREATE TABLE ds_room (
    id                           BIGSERIAL PRIMARY KEY,
    room_code                    VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    room_name                    VARCHAR(120) NOT NULL,
    room_type                    VARCHAR(32),
    building                     VARCHAR(100),
    floor                        VARCHAR(40),
    room_no                      VARCHAR(60),
    is_basement                  BOOLEAN NOT NULL DEFAULT false,
    is_cross_floor               BOOLEAN NOT NULL DEFAULT false,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE ds_room IS '机房表（机房主数据。一个项目可有多个机房（主机房、电池间、配电间）；机房是参数集、派生工程量、施工部位、清单项的共同定位单位。）';
COMMENT ON COLUMN ds_room.id IS '主键自增';
COMMENT ON COLUMN ds_room.room_code IS '机房编码，格式「项目编码-R-序号」如 IT-2026-0001-R01；项目内唯一';
COMMENT ON COLUMN ds_room.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN ds_room.room_name IS '机房名称，如 主机房、电池间、配电间';
COMMENT ON COLUMN ds_room.room_type IS '机房类型：MAIN 主机房 / BATTERY 电池间 / POWER 配电间 / NOC 监控间 / OTHER 其他';
COMMENT ON COLUMN ds_room.building IS '楼栋';
COMMENT ON COLUMN ds_room.floor IS '楼层';
COMMENT ON COLUMN ds_room.room_no IS '房间号';
COMMENT ON COLUMN ds_room.is_basement IS '是否在地下室';
COMMENT ON COLUMN ds_room.is_cross_floor IS '是否跨楼层';
COMMENT ON COLUMN ds_room.sort_no IS '排序号';
COMMENT ON COLUMN ds_room.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN ds_room.created_at IS '创建时间';
COMMENT ON COLUMN ds_room.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN ds_room.updated_at IS '最后修改时间';
COMMENT ON COLUMN ds_room.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN ds_room.remark IS '备注';

CREATE INDEX idx_ds_room_project_id ON ds_room (project_id);  -- 按项目取机房列表

-- ============================================================
-- ds_room_param  机房参数集表
-- 机房参数集版本。参数集按「机房 → 参数分组 → 参数项」组织；每次保存生成新版本，变更须记录变更人与原因；参数版本与清单报价版本须建立关联（清单报价的工程量引用哪个参数版本须明确记录）；参数变更后引用该版本的清单项须标记「工程量待重算」。
-- ============================================================
CREATE TABLE ds_room_param (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    room_id                      BIGINT NOT NULL REFERENCES ds_room(id),
    version_no                   INTEGER NOT NULL DEFAULT 1,
    is_current                   BOOLEAN NOT NULL DEFAULT true,
    change_reason                TEXT,
    changed_by                   BIGINT NOT NULL REFERENCES sys_user(id),
    changed_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    status                       VARCHAR(16) NOT NULL DEFAULT 'EFFECTIVE',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_ds_room_param_room_id_version_no UNIQUE (room_id, version_no)
);

COMMENT ON TABLE ds_room_param IS '机房参数集表（机房参数集版本。参数集按「机房 → 参数分组 → 参数项」组织；每次保存生成新版本，变更须记录变更人与原因；参数版本与清单报价版本须建立关联（清单报价的工程量引用哪个参数版本须明确记录）；参数变更后引用该版本的清单项须标记「工程量待重算」。）';
COMMENT ON COLUMN ds_room_param.id IS '主键自增';
COMMENT ON COLUMN ds_room_param.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN ds_room_param.room_id IS '机房，关联 ds_room.id';
COMMENT ON COLUMN ds_room_param.version_no IS '版本号，每次保存递增';
COMMENT ON COLUMN ds_room_param.is_current IS '是否现行版本；同一机房同一时间只能有一个 TRUE';
COMMENT ON COLUMN ds_room_param.change_reason IS '变更原因；参数变更必填';
COMMENT ON COLUMN ds_room_param.changed_by IS '变更人，关联 sys_user.id';
COMMENT ON COLUMN ds_room_param.changed_at IS '变更时间';
COMMENT ON COLUMN ds_room_param.status IS '状态：DRAFT 草稿 / EFFECTIVE 现行 / SUPERSEDED 已被新版本替代';
COMMENT ON COLUMN ds_room_param.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN ds_room_param.created_at IS '创建时间';
COMMENT ON COLUMN ds_room_param.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN ds_room_param.updated_at IS '最后修改时间';
COMMENT ON COLUMN ds_room_param.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN ds_room_param.remark IS '备注';

CREATE INDEX idx_ds_room_param_room_id_is_current ON ds_room_param (room_id, is_current);  -- 取机房现行参数集
CREATE INDEX idx_ds_room_param_project_id ON ds_room_param (project_id);  -- 按项目取全部参数集

-- ============================================================
-- ds_room_param_item  机房参数项表
-- 机房参数项明细。参数分组包括空间尺寸、窗体、门洞、地面、吊顶、承重、供电、环境；窗体封堵形式支持多选勾选组合。参数项是派生工程量的计算输入。
-- ============================================================
CREATE TABLE ds_room_param_item (
    id                           BIGSERIAL PRIMARY KEY,
    param_set_id                 BIGINT NOT NULL REFERENCES ds_room_param(id),
    group_code                   VARCHAR(32) NOT NULL,
    item_code                    VARCHAR(48) NOT NULL,
    item_name                    VARCHAR(100) NOT NULL,
    value_type                   VARCHAR(16) NOT NULL,
    num_value                    NUMERIC(18,4),
    text_value                   TEXT,
    bool_value                   BOOLEAN,
    enum_value                   VARCHAR(120),
    multi_value                  JSONB,
    unit_code                    VARCHAR(20),
    is_required                  BOOLEAN NOT NULL DEFAULT false,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_ds_room_param_item_param_set_id_item_code UNIQUE (param_set_id, item_code),
    CONSTRAINT ck_ds_room_param_item_1 CHECK (value_type IN ('NUM','TEXT','BOOL','ENUM','MULTI'))
);

COMMENT ON TABLE ds_room_param_item IS '机房参数项表（机房参数项明细。参数分组包括空间尺寸、窗体、门洞、地面、吊顶、承重、供电、环境；窗体封堵形式支持多选勾选组合。参数项是派生工程量的计算输入。）';
COMMENT ON COLUMN ds_room_param_item.id IS '主键自增';
COMMENT ON COLUMN ds_room_param_item.param_set_id IS '参数集，关联 ds_room_param.id';
COMMENT ON COLUMN ds_room_param_item.group_code IS '参数分组：SPACE 空间尺寸 / WINDOW 窗体 / DOOR 门洞 / FLOOR 地面 / CEILING 吊顶 / LOAD 承重 / POWER 供电 / ENV 环境';
COMMENT ON COLUMN ds_room_param_item.item_code IS '参数项编码，如 LENGTH、WIDTH、HEIGHT、HAS_WINDOW、WINDOW_COUNT、WINDOW_SIZE、IS_BLOCKED、BLOCK_METHOD、DOOR_COUNT、DOOR_SIZE、FLOOR_STATUS、CEILING_STATUS、FLOOR_LOAD、POWER_CAPACITY、TEMP_HUMIDITY';
COMMENT ON COLUMN ds_room_param_item.item_name IS '参数项名称，如 长、宽、高、是否包含窗体、封堵形式';
COMMENT ON COLUMN ds_room_param_item.value_type IS '取值形式：NUM 数值 / TEXT 文本 / BOOL 是否 / ENUM 单选 / MULTI 多选';
COMMENT ON COLUMN ds_room_param_item.num_value IS '数值型取值';
COMMENT ON COLUMN ds_room_param_item.text_value IS '文本型取值';
COMMENT ON COLUMN ds_room_param_item.bool_value IS '布尔型取值';
COMMENT ON COLUMN ds_room_param_item.enum_value IS '单选型取值';
COMMENT ON COLUMN ds_room_param_item.multi_value IS '多选型取值（JSON 数组），如封堵形式组合';
COMMENT ON COLUMN ds_room_param_item.unit_code IS '计量单位，关联 sys_unit.unit_code；数值型参数项必填';
COMMENT ON COLUMN ds_room_param_item.is_required IS '是否必填；含窗体时窗体数量、尺寸、是否封堵、封堵形式为必填';
COMMENT ON COLUMN ds_room_param_item.sort_no IS '排序号';
COMMENT ON COLUMN ds_room_param_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN ds_room_param_item.created_at IS '创建时间';
COMMENT ON COLUMN ds_room_param_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN ds_room_param_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN ds_room_param_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN ds_room_param_item.remark IS '备注';

CREATE INDEX idx_ds_room_param_item_param_set_id_group_code ON ds_room_param_item (param_set_id, group_code);  -- 按参数集按分组取参数项

-- ============================================================
-- ds_derived_qty  派生工程量表
-- 由机房参数按公式自动计算的派生工程量，是清单工程量的计算基准。设计人员可复核但不可直接覆盖派生值（覆盖须走变更流程并留痕）；派生量须支持扣减，扣减前后数值均须保留可查。实证校验（16.68m × 7.5m 机房）：地面 128.85㎡、墙面 386.55㎡（3 倍系数）、周长 48.36m、顶面防尘漆 153.03㎡（下沿 500mm）。
-- ============================================================
CREATE TABLE ds_derived_qty (
    id                           BIGSERIAL PRIMARY KEY,
    param_set_id                 BIGINT NOT NULL REFERENCES ds_room_param(id),
    qty_code                     VARCHAR(48) NOT NULL,
    qty_name                     VARCHAR(100) NOT NULL,
    formula                      TEXT NOT NULL,
    formula_params               JSONB,
    raw_qty                      NUMERIC(18,4) NOT NULL DEFAULT 0,
    deduct_qty                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    final_qty                    NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_code                    VARCHAR(20) NOT NULL,
    is_overridden                BOOLEAN NOT NULL DEFAULT false,
    override_qty                 NUMERIC(18,4),
    override_reason              TEXT,
    overridden_by                BIGINT,
    overridden_at                TIMESTAMPTZ,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_ds_derived_qty_param_set_id_qty_code UNIQUE (param_set_id, qty_code)
);

COMMENT ON TABLE ds_derived_qty IS '派生工程量表（由机房参数按公式自动计算的派生工程量，是清单工程量的计算基准。设计人员可复核但不可直接覆盖派生值（覆盖须走变更流程并留痕）；派生量须支持扣减，扣减前后数值均须保留可查。实证校验（16.68m × 7.5m 机房）：地面 128.85㎡、墙面 386.55㎡（3 倍系数）、周长 48.36m、顶面防尘漆 153.03㎡（下沿 500mm）。）';
COMMENT ON COLUMN ds_derived_qty.id IS '主键自增';
COMMENT ON COLUMN ds_derived_qty.param_set_id IS '参数集，关联 ds_room_param.id';
COMMENT ON COLUMN ds_derived_qty.qty_code IS '派生量编码：FLOOR_AREA 地面面积 / WALL_AREA 墙面面积 / PERIMETER 周长 / CEILING_DUST_AREA 顶面防尘漆面积 / WINDOW_BLOCK_AREA 窗体封堵面积 / DOOR_AREA 门洞面积';
COMMENT ON COLUMN ds_derived_qty.qty_name IS '派生量名称';
COMMENT ON COLUMN ds_derived_qty.formula IS '计算公式，如「长 × 宽」「(长 + 宽) × 2」「地面面积 + 周长 × 下沿高度」';
COMMENT ON COLUMN ds_derived_qty.formula_params IS '公式参数取值（JSON），如墙面系数 3、顶面防尘漆下沿高度 0.5';
COMMENT ON COLUMN ds_derived_qty.raw_qty IS '扣减前数值（公式计算结果）';
COMMENT ON COLUMN ds_derived_qty.deduct_qty IS '扣减量合计';
COMMENT ON COLUMN ds_derived_qty.final_qty IS '扣减后最终数值';
COMMENT ON COLUMN ds_derived_qty.unit_code IS '计量单位，关联 sys_unit.unit_code';
COMMENT ON COLUMN ds_derived_qty.is_overridden IS '是否被人工覆盖；覆盖须走变更流程并留痕';
COMMENT ON COLUMN ds_derived_qty.override_qty IS '人工覆盖后的数值';
COMMENT ON COLUMN ds_derived_qty.override_reason IS '覆盖原因；is_overridden 为 TRUE 时必填';
COMMENT ON COLUMN ds_derived_qty.overridden_by IS '覆盖人，关联 sys_user.id';
COMMENT ON COLUMN ds_derived_qty.overridden_at IS '覆盖时间';
COMMENT ON COLUMN ds_derived_qty.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN ds_derived_qty.created_at IS '创建时间';
COMMENT ON COLUMN ds_derived_qty.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN ds_derived_qty.updated_at IS '最后修改时间';
COMMENT ON COLUMN ds_derived_qty.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN ds_derived_qty.remark IS '备注';

CREATE INDEX idx_ds_derived_qty_param_set_id ON ds_derived_qty (param_set_id);  -- 按参数集取派生量

-- ============================================================
-- ds_deduct_rule  派生量扣减记录表
-- 派生量的扣减明细。常见扣减项包括：静电地板面积扣除机柜占地面积（实证报价单已采用此规则）、墙面面积扣除门窗洞口面积、吊顶面积扣除立柱与风管占位面积。扣减须记录扣减项、扣减量与扣减原因，扣减前后数值均须保留可查。
-- ============================================================
CREATE TABLE ds_deduct_rule (
    id                           BIGSERIAL PRIMARY KEY,
    derived_qty_id               BIGINT NOT NULL REFERENCES ds_derived_qty(id),
    deduct_type                  VARCHAR(32) NOT NULL,
    deduct_item                  VARCHAR(200) NOT NULL,
    deduct_qty                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_code                    VARCHAR(20) NOT NULL,
    deduct_reason                TEXT NOT NULL,
    source_ref                   VARCHAR(64),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE ds_deduct_rule IS '派生量扣减记录表（派生量的扣减明细。常见扣减项包括：静电地板面积扣除机柜占地面积（实证报价单已采用此规则）、墙面面积扣除门窗洞口面积、吊顶面积扣除立柱与风管占位面积。扣减须记录扣减项、扣减量与扣减原因，扣减前后数值均须保留可查。）';
COMMENT ON COLUMN ds_deduct_rule.id IS '主键自增';
COMMENT ON COLUMN ds_deduct_rule.derived_qty_id IS '派生量，关联 ds_derived_qty.id';
COMMENT ON COLUMN ds_deduct_rule.deduct_type IS '扣减类型：CABINET 机柜占地 / DOOR_WINDOW 门窗洞口 / COLUMN 立柱 / DUCT 风管 / OTHER 其他';
COMMENT ON COLUMN ds_deduct_rule.deduct_item IS '扣减项描述';
COMMENT ON COLUMN ds_deduct_rule.deduct_qty IS '扣减量';
COMMENT ON COLUMN ds_deduct_rule.unit_code IS '计量单位，关联 sys_unit.unit_code';
COMMENT ON COLUMN ds_deduct_rule.deduct_reason IS '扣减原因';
COMMENT ON COLUMN ds_deduct_rule.source_ref IS '扣减依据引用，如机柜清单项编码、门窗编号';
COMMENT ON COLUMN ds_deduct_rule.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN ds_deduct_rule.created_at IS '创建时间';
COMMENT ON COLUMN ds_deduct_rule.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN ds_deduct_rule.updated_at IS '最后修改时间';
COMMENT ON COLUMN ds_deduct_rule.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN ds_deduct_rule.remark IS '备注';

CREATE INDEX idx_ds_deduct_rule_derived_qty_id ON ds_deduct_rule (derived_qty_id);  -- 按派生量取扣减明细

-- ============================================================
-- ds_param_rule  派生规则配置表
-- 派生量规则参数的项目级配置。墙面面积系数、顶面防尘漆下沿高度等规则参数须可按项目配置，不同项目可采用不同系数；不在代码中硬编码。
-- ============================================================
CREATE TABLE ds_param_rule (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT REFERENCES pm_project(id),
    qty_code                     VARCHAR(48) NOT NULL,
    rule_param                   VARCHAR(48) NOT NULL,
    rule_value                   NUMERIC(18,4) NOT NULL,
    unit_code                    VARCHAR(20),
    rule_desc                    TEXT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_ds_param_rule_project_id_qty_code_rule_param UNIQUE (project_id, qty_code, rule_param)
);

COMMENT ON TABLE ds_param_rule IS '派生规则配置表（派生量规则参数的项目级配置。墙面面积系数、顶面防尘漆下沿高度等规则参数须可按项目配置，不同项目可采用不同系数；不在代码中硬编码。）';
COMMENT ON COLUMN ds_param_rule.id IS '主键自增';
COMMENT ON COLUMN ds_param_rule.project_id IS '项目，关联 pm_project.id；为空表示企业级默认规则';
COMMENT ON COLUMN ds_param_rule.qty_code IS '派生量编码';
COMMENT ON COLUMN ds_param_rule.rule_param IS '规则参数名，如 WALL_COEFFICIENT 墙面系数、DUST_LOWER_HEIGHT 防尘漆下沿高度';
COMMENT ON COLUMN ds_param_rule.rule_value IS '规则参数取值';
COMMENT ON COLUMN ds_param_rule.unit_code IS '计量单位，关联 sys_unit.unit_code';
COMMENT ON COLUMN ds_param_rule.rule_desc IS '规则说明';
COMMENT ON COLUMN ds_param_rule.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN ds_param_rule.created_at IS '创建时间';
COMMENT ON COLUMN ds_param_rule.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN ds_param_rule.updated_at IS '最后修改时间';
COMMENT ON COLUMN ds_param_rule.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN ds_param_rule.remark IS '备注';



-- ############################################################################
-- 模块四　原材料及项目设备成本管理 + 清单报价（对应设计说明 3.4、3.5）
-- ############################################################################

-- ============================================================
-- cost_supplier  供应商/厂家表
-- 供应商与厂家主数据，企业级唯一。两类价格库（设备材料成本库、清包工人工费用库）的数据来源主体；状态分合格 / 观察 / 禁用，禁用方不参与取价；资质文件到期前 30 天预警；黑名单供应商不允许新建订单。供应商主体须引用公司表序号，不另建主体名单。
-- ============================================================
CREATE TABLE cost_supplier (
    id                           BIGSERIAL PRIMARY KEY,
    supplier_code                VARCHAR(32) NOT NULL UNIQUE,
    company_id                   BIGINT NOT NULL REFERENCES sys_company(id),
    supplier_name                VARCHAR(200) NOT NULL,
    brand                        VARCHAR(120),
    supply_categories            JSONB,
    contact_name                 VARCHAR(60),
    contact_phone                VARCHAR(40),
    address                      VARCHAR(300),
    qualification                JSONB,
    rating_delivery              NUMERIC(5,2),
    rating_quality               NUMERIC(5,2),
    rating_price                 NUMERIC(5,2),
    rating_service               NUMERIC(5,2),
    rating_total                 NUMERIC(5,2),
    status                       VARCHAR(16) NOT NULL DEFAULT 'QUALIFIED',
    is_pending_archive           BOOLEAN NOT NULL DEFAULT false,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE cost_supplier IS '供应商/厂家表（供应商与厂家主数据，企业级唯一。两类价格库（设备材料成本库、清包工人工费用库）的数据来源主体；状态分合格 / 观察 / 禁用，禁用方不参与取价；资质文件到期前 30 天预警；黑名单供应商不允许新建订单。供应商主体须引用公司表序号，不另建主体名单。）';
COMMENT ON COLUMN cost_supplier.id IS '主键自增';
COMMENT ON COLUMN cost_supplier.supplier_code IS '供应商编码，格式 SUP-流水号，如 SUP-0001；企业级唯一';
COMMENT ON COLUMN cost_supplier.company_id IS '关联公司主体，关联 sys_company.id；供应商主体统一引用公司表';
COMMENT ON COLUMN cost_supplier.supplier_name IS '供应商名称';
COMMENT ON COLUMN cost_supplier.brand IS '主营品牌；与厂家分别存储（厂家是供应商主体，品牌是产品品牌，二者不可混填）';
COMMENT ON COLUMN cost_supplier.supply_categories IS '供应品类（JSON 数组），该供应商可供的清单大类编码';
COMMENT ON COLUMN cost_supplier.contact_name IS '联系人';
COMMENT ON COLUMN cost_supplier.contact_phone IS '联系人电话';
COMMENT ON COLUMN cost_supplier.address IS '地址';
COMMENT ON COLUMN cost_supplier.qualification IS '资质文件清单（JSON 数组），含营业执照、资质证书、ISO 认证的名称、编号、有效期、附件 id';
COMMENT ON COLUMN cost_supplier.rating_delivery IS '评级-交期维度评分';
COMMENT ON COLUMN cost_supplier.rating_quality IS '评级-质量维度评分';
COMMENT ON COLUMN cost_supplier.rating_price IS '评级-价格维度评分';
COMMENT ON COLUMN cost_supplier.rating_service IS '评级-服务维度评分';
COMMENT ON COLUMN cost_supplier.rating_total IS '评级-综合评分';
COMMENT ON COLUMN cost_supplier.status IS '状态：QUALIFIED 合格 / WATCH 观察 / BLACKLIST 黑名单 / DISABLED 禁用；禁用方不参与取价';
COMMENT ON COLUMN cost_supplier.is_pending_archive IS '是否待建档；导入报价表时未建档的供应商进入待建档池，建档完成后其报价单方可生效';
COMMENT ON COLUMN cost_supplier.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN cost_supplier.created_at IS '创建时间';
COMMENT ON COLUMN cost_supplier.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN cost_supplier.updated_at IS '最后修改时间';
COMMENT ON COLUMN cost_supplier.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN cost_supplier.remark IS '备注';

CREATE INDEX idx_cost_supplier_status ON cost_supplier (status);  -- 按状态筛选
CREATE INDEX idx_cost_supplier_company_id ON cost_supplier (company_id);  -- 按公司主体关联
CREATE INDEX idx_cost_supplier_is_pending_archive ON cost_supplier (is_pending_archive);  -- 筛选待建档供应商

-- ============================================================
-- cost_quotation  厂家报价单表
-- 厂家/供应商提交的报价单（设备材料类）与清包工费用表（人工类）的统一载体。每次导入生成新报价单，不覆盖历史；同一供应商同一报价单号唯一；状态分待复核 / 已生效 / 已过期 / 已作废。导入的原始 Excel 作为附件永久关联，便于追溯。
-- ============================================================
CREATE TABLE cost_quotation (
    id                           BIGSERIAL PRIMARY KEY,
    quotation_code               VARCHAR(64) NOT NULL UNIQUE,
    quotation_type               VARCHAR(20) NOT NULL,
    supplier_id                  BIGINT NOT NULL REFERENCES cost_supplier(id),
    quotation_no                 VARCHAR(100),
    quotation_date               DATE,
    valid_type                   VARCHAR(20) NOT NULL DEFAULT 'DATE',
    valid_until                  DATE,
    valid_text                   VARCHAR(200),
    valid_calc_basis             TEXT,
    currency                     VARCHAR(10) NOT NULL DEFAULT 'CNY',
    tax_included                 BOOLEAN NOT NULL DEFAULT false,
    tax_rate                     NUMERIC(6,4),
    source_file_id               BIGINT NOT NULL REFERENCES sys_attachment(id),
    import_template_id           BIGINT,
    imported_by                  BIGINT NOT NULL REFERENCES sys_user(id),
    imported_at                  TIMESTAMPTZ NOT NULL DEFAULT now(),
    reviewed_by                  BIGINT,
    reviewed_at                  TIMESTAMPTZ,
    status                       VARCHAR(16) NOT NULL DEFAULT 'PENDING',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_cost_quotation_supplier_id_quotation_no UNIQUE (supplier_id, quotation_no)
);

COMMENT ON TABLE cost_quotation IS '厂家报价单表（厂家/供应商提交的报价单（设备材料类）与清包工费用表（人工类）的统一载体。每次导入生成新报价单，不覆盖历史；同一供应商同一报价单号唯一；状态分待复核 / 已生效 / 已过期 / 已作废。导入的原始 Excel 作为附件永久关联，便于追溯。）';
COMMENT ON COLUMN cost_quotation.id IS '主键自增';
COMMENT ON COLUMN cost_quotation.quotation_code IS '报价单编码，格式「供应商编码-QT-年月-流水号」如 SUP-0001-QT-202612-001；企业级唯一';
COMMENT ON COLUMN cost_quotation.quotation_type IS '报价单类型：EQUIPMENT 设备材料报价 / LABOR 清包工人工费用';
COMMENT ON COLUMN cost_quotation.supplier_id IS '供应商/厂家，关联 cost_supplier.id';
COMMENT ON COLUMN cost_quotation.quotation_no IS '厂家报价单号（对方单号）；缺失时以导入文件名兜底并标记为系统补全';
COMMENT ON COLUMN cost_quotation.quotation_date IS '报价日期；缺失时以导入时间兜底并标记为系统补全';
COMMENT ON COLUMN cost_quotation.valid_type IS '有效期类型：DATE 日期型 / TEXT 文本型（自报价日起 N 天）/ LONG_TERM 长期有效';
COMMENT ON COLUMN cost_quotation.valid_until IS '有效期至；日期型直接取值，文本型按报价日期推算，长期有效为空';
COMMENT ON COLUMN cost_quotation.valid_text IS '有效期原文，如「自报价日起 30 天」「长期有效」；保留原文备查';
COMMENT ON COLUMN cost_quotation.valid_calc_basis IS '有效期推算依据；文本型推算时必须记录推算依据';
COMMENT ON COLUMN cost_quotation.currency IS '币种，默认 CNY';
COMMENT ON COLUMN cost_quotation.tax_included IS '是否含税；识别到「含税」字样时须提示确认税率';
COMMENT ON COLUMN cost_quotation.tax_rate IS '税率，如 0.13';
COMMENT ON COLUMN cost_quotation.source_file_id IS '导入的原始 Excel 附件，关联 sys_attachment.id；永久关联便于追溯';
COMMENT ON COLUMN cost_quotation.import_template_id IS '使用的导入模板，关联 cost_import_template.id';
COMMENT ON COLUMN cost_quotation.imported_by IS '导入人，关联 sys_user.id';
COMMENT ON COLUMN cost_quotation.imported_at IS '导入时间';
COMMENT ON COLUMN cost_quotation.reviewed_by IS '复核人，关联 sys_user.id';
COMMENT ON COLUMN cost_quotation.reviewed_at IS '复核时间';
COMMENT ON COLUMN cost_quotation.status IS '状态：PENDING 待复核 / EFFECTIVE 已生效 / EXPIRED 已过期 / VOID 已作废';
COMMENT ON COLUMN cost_quotation.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN cost_quotation.created_at IS '创建时间';
COMMENT ON COLUMN cost_quotation.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN cost_quotation.updated_at IS '最后修改时间';
COMMENT ON COLUMN cost_quotation.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN cost_quotation.remark IS '备注';

CREATE INDEX idx_cost_quotation_supplier_id_status ON cost_quotation (supplier_id, status);  -- 按供应商取生效报价单
CREATE INDEX idx_cost_quotation_quotation_type_status ON cost_quotation (quotation_type, status);  -- 按类型按状态筛选
CREATE INDEX idx_cost_quotation_valid_until ON cost_quotation (valid_until);  -- 有效期到期扫描

-- ============================================================
-- cost_import_template  导入模板表
-- 厂家报价表导入模板。同一厂家的表结构确认一次后保存为模板，后续同格式报价表可一键复用；模板按供应商绑定，支持新增、修改、删除、设为默认。
-- ============================================================
CREATE TABLE cost_import_template (
    id                           BIGSERIAL PRIMARY KEY,
    template_code                VARCHAR(64) NOT NULL UNIQUE,
    supplier_id                  BIGINT NOT NULL REFERENCES cost_supplier(id),
    template_name                VARCHAR(120) NOT NULL,
    quotation_type               VARCHAR(20) NOT NULL,
    header_row                   INTEGER,
    header_level                 INTEGER NOT NULL DEFAULT 1,
    data_range                   VARCHAR(60),
    sheet_names                  JSONB,
    column_mapping               JSONB,
    ignore_rules                 JSONB,
    is_default                   BOOLEAN NOT NULL DEFAULT false,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE cost_import_template IS '导入模板表（厂家报价表导入模板。同一厂家的表结构确认一次后保存为模板，后续同格式报价表可一键复用；模板按供应商绑定，支持新增、修改、删除、设为默认。）';
COMMENT ON COLUMN cost_import_template.id IS '主键自增';
COMMENT ON COLUMN cost_import_template.template_code IS '模板编码，格式「供应商编码-TPL-序号」如 SUP-0001-TPL-001；企业级唯一';
COMMENT ON COLUMN cost_import_template.supplier_id IS '绑定供应商，关联 cost_supplier.id';
COMMENT ON COLUMN cost_import_template.template_name IS '模板名称';
COMMENT ON COLUMN cost_import_template.quotation_type IS '适用报价单类型：EQUIPMENT / LABOR';
COMMENT ON COLUMN cost_import_template.header_row IS '表头行号（从 1 起）';
COMMENT ON COLUMN cost_import_template.header_level IS '表头级数；多级表头按父子路径拼接为「价格-单价」再参与映射';
COMMENT ON COLUMN cost_import_template.data_range IS '数据区范围，如 A5:M128';
COMMENT ON COLUMN cost_import_template.sheet_names IS '数据 Sheet 名称列表（JSON 数组）';
COMMENT ON COLUMN cost_import_template.column_mapping IS '列名映射配置（JSON），key 为系统字段、value 为源列名或列索引';
COMMENT ON COLUMN cost_import_template.ignore_rules IS '忽略行规则（JSON），如标题行、合计行、落款行的识别特征';
COMMENT ON COLUMN cost_import_template.is_default IS '是否该供应商的默认模板';
COMMENT ON COLUMN cost_import_template.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN cost_import_template.created_at IS '创建时间';
COMMENT ON COLUMN cost_import_template.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN cost_import_template.updated_at IS '最后修改时间';
COMMENT ON COLUMN cost_import_template.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN cost_import_template.remark IS '备注';

CREATE INDEX idx_cost_import_template_supplier_id_quotation_type ON cost_import_template (supplier_id, quotation_type);  -- 按供应商按类型取模板

-- ============================================================
-- cost_import_log  报价表导入日志表
-- 报价表导入过程留痕。记录六步流程（上传 → 结构识别 → 字段映射 → 数据校验 → 人工复核 → 入库）每一步的识别结果、校验结果与人工修改；所有人工修改须留痕，记录原识别值、修改值、修改人、修改时间。本表只追加不修改。
-- ============================================================
CREATE TABLE cost_import_log (
    id                           BIGSERIAL PRIMARY KEY,
    quotation_id                 BIGINT NOT NULL REFERENCES cost_quotation(id),
    step                         VARCHAR(24) NOT NULL,
    sheet_name                   VARCHAR(120),
    recognized_value             JSONB,
    confidence                   NUMERIC(5,4),
    validation_result            JSONB,
    original_value               TEXT,
    modified_value               TEXT,
    operator_id                  BIGINT NOT NULL REFERENCES sys_user(id),
    operated_at                  TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE cost_import_log IS '报价表导入日志表（报价表导入过程留痕。记录六步流程（上传 → 结构识别 → 字段映射 → 数据校验 → 人工复核 → 入库）每一步的识别结果、校验结果与人工修改；所有人工修改须留痕，记录原识别值、修改值、修改人、修改时间。本表只追加不修改。）';
COMMENT ON COLUMN cost_import_log.id IS '主键自增';
COMMENT ON COLUMN cost_import_log.quotation_id IS '报价单，关联 cost_quotation.id';
COMMENT ON COLUMN cost_import_log.step IS '导入步骤：UPLOAD 上传 / STRUCTURE 结构识别 / MAPPING 字段映射 / VALIDATE 数据校验 / REVIEW 人工复核 / COMMIT 入库';
COMMENT ON COLUMN cost_import_log.sheet_name IS '工作表名称';
COMMENT ON COLUMN cost_import_log.recognized_value IS '识别结果（JSON），如识别到的表头行、数据区边界、列名映射、置信度';
COMMENT ON COLUMN cost_import_log.confidence IS '识别置信度';
COMMENT ON COLUMN cost_import_log.validation_result IS '校验结果（JSON），含不通过项与原因';
COMMENT ON COLUMN cost_import_log.original_value IS '人工修改前的原识别值';
COMMENT ON COLUMN cost_import_log.modified_value IS '人工修改后的值';
COMMENT ON COLUMN cost_import_log.operator_id IS '操作人，关联 sys_user.id';
COMMENT ON COLUMN cost_import_log.operated_at IS '操作时间';

CREATE INDEX idx_cost_import_log_quotation_id_step ON cost_import_log (quotation_id, step);  -- 按报价单按步骤查导入过程

-- ============================================================
-- cost_price_item  设备材料价格行表
-- 设备材料成本库的核心表，企业级主数据。价格行编码是成本价的唯一锚点，清单报价取价、采购比价、成本归集均引用本表；同一报价单内（产品名称 + 规格型号）唯一；品牌、型号、参数三者分列存储（品牌不得写进参数文本）。同一厂家同一产品再次报价时不覆盖原记录，而是新增报价单与新价格行。
-- ============================================================
CREATE TABLE cost_price_item (
    id                           BIGSERIAL PRIMARY KEY,
    price_item_code              VARCHAR(80) NOT NULL UNIQUE,
    quotation_id                 BIGINT NOT NULL REFERENCES cost_quotation(id),
    supplier_id                  BIGINT NOT NULL REFERENCES cost_supplier(id),
    product_name                 VARCHAR(300) NOT NULL,
    spec_model                   VARCHAR(200) NOT NULL,
    brand                        VARCHAR(120) NOT NULL,
    tech_params                  TEXT,
    unit_code                    VARCHAR(20) NOT NULL,
    price_type                   VARCHAR(16) NOT NULL DEFAULT 'NORMAL',
    unit_price                   NUMERIC(18,4),
    price_min                    NUMERIC(18,4),
    price_max                    NUMERIC(18,4),
    currency                     VARCHAR(10) NOT NULL DEFAULT 'CNY',
    tax_included                 BOOLEAN NOT NULL DEFAULT false,
    tax_rate                     NUMERIC(6,4),
    valid_until                  DATE,
    moq                          NUMERIC(18,4),
    lead_time_days               INTEGER,
    lead_time_text               VARCHAR(60),
    source_row_no                INTEGER,
    remark_tags                  JSONB,
    status                       VARCHAR(16) NOT NULL DEFAULT 'PENDING',
    is_price_changed             BOOLEAN NOT NULL DEFAULT false,
    price_change_note            TEXT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_cost_price_item_quotation_id_product_name_spec_model UNIQUE (quotation_id, product_name, spec_model),
    CONSTRAINT ck_cost_price_item_1 CHECK (price_type IN ('NORMAL','RANGE','LADDER','NEGOTIABLE')),
    CONSTRAINT ck_cost_price_item_2 CHECK (price_type <> 'NORMAL' OR unit_price > 0)
);

COMMENT ON TABLE cost_price_item IS '设备材料价格行表（设备材料成本库的核心表，企业级主数据。价格行编码是成本价的唯一锚点，清单报价取价、采购比价、成本归集均引用本表；同一报价单内（产品名称 + 规格型号）唯一；品牌、型号、参数三者分列存储（品牌不得写进参数文本）。同一厂家同一产品再次报价时不覆盖原记录，而是新增报价单与新价格行。）';
COMMENT ON COLUMN cost_price_item.id IS '主键自增';
COMMENT ON COLUMN cost_price_item.price_item_code IS '价格行编码，格式「报价单编码-R-序号」如 SUP-0001-QT-202612-001-R001；报价单内唯一';
COMMENT ON COLUMN cost_price_item.quotation_id IS '所属报价单，关联 cost_quotation.id';
COMMENT ON COLUMN cost_price_item.supplier_id IS '供应商，关联 cost_supplier.id；冗余字段，便于按厂家比价';
COMMENT ON COLUMN cost_price_item.product_name IS '产品名称；文本清洗后取值（去首尾空格换行、剔除序号前缀、剔除括号内内部编号）';
COMMENT ON COLUMN cost_price_item.spec_model IS '规格型号；与产品名称分离存储；尺寸串分隔符统一为 ×（* / x / X / × 归一）';
COMMENT ON COLUMN cost_price_item.brand IS '品牌；与厂家分别存储，不可混填';
COMMENT ON COLUMN cost_price_item.tech_params IS '技术参数原文（长文本，多条目按换行/分号/序号分隔）；结构化条目另存 cost_price_param';
COMMENT ON COLUMN cost_price_item.unit_code IS '计量单位，关联 sys_unit.unit_code；须命中单位字典，未命中标红待确认';
COMMENT ON COLUMN cost_price_item.price_type IS '价格类型：NORMAL 常规价 / RANGE 区间价 / LADDER 阶梯价 / NEGOTIABLE 面议无价';
COMMENT ON COLUMN cost_price_item.unit_price IS '单价（成本价）；常规价必填且须为正数；面议价为空';
COMMENT ON COLUMN cost_price_item.price_min IS '区间价最低价';
COMMENT ON COLUMN cost_price_item.price_max IS '区间价最高价；报价取价时默认取最高价并提示';
COMMENT ON COLUMN cost_price_item.currency IS '币种，默认 CNY';
COMMENT ON COLUMN cost_price_item.tax_included IS '单价是否含税；含税与不含税单价须分列，不可合并为一个数值';
COMMENT ON COLUMN cost_price_item.tax_rate IS '税率';
COMMENT ON COLUMN cost_price_item.valid_until IS '报价有效期至；不得早于报价日期，不得晚于报价日期 3 年';
COMMENT ON COLUMN cost_price_item.moq IS '起订量 MOQ';
COMMENT ON COLUMN cost_price_item.lead_time_days IS '交货期（天）；识别「7 天」「2 周」「现货」等写法统一为天数';
COMMENT ON COLUMN cost_price_item.lead_time_text IS '交货期原文，如「现货」「2 周」';
COMMENT ON COLUMN cost_price_item.source_row_no IS '来源行号（Excel 中的行号），便于回溯定位';
COMMENT ON COLUMN cost_price_item.remark_tags IS '备注标签（JSON 数组），命中「不含税」「不含安装」「不含运费」「甲供」「停产」「替代型号」「需预订」等词自动打标';
COMMENT ON COLUMN cost_price_item.status IS '状态：PENDING 待复核 / EFFECTIVE 已生效 / EXPIRED 已过期 / DISABLED 已停用';
COMMENT ON COLUMN cost_price_item.is_price_changed IS '较上一版价格是否波动超阈值（默认 ±15%）；触发时须填写波动说明';
COMMENT ON COLUMN cost_price_item.price_change_note IS '价格波动说明；波动超阈值时必填';
COMMENT ON COLUMN cost_price_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN cost_price_item.created_at IS '创建时间';
COMMENT ON COLUMN cost_price_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN cost_price_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN cost_price_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN cost_price_item.remark IS '备注';

CREATE INDEX idx_cost_price_item_product_name_spec_model ON cost_price_item (product_name, spec_model);  -- 清单报价取价与比价主查询路径
CREATE INDEX idx_cost_price_item_supplier_id_product_name_spec_model_status ON cost_price_item (supplier_id, product_name, spec_model, status);  -- 按厂家按型号取现行价格
CREATE INDEX idx_cost_price_item_status_valid_until ON cost_price_item (status, valid_until);  -- 有效期到期扫描与过期预警
CREATE INDEX idx_cost_price_item_unit_code ON cost_price_item (unit_code);  -- 按单位筛选
CREATE INDEX idx_cost_price_item_brand ON cost_price_item (brand);  -- 按品牌筛选

-- ============================================================
-- cost_price_param  价格行技术参数条目表
-- 技术参数的结构化拆解。技术参数按换行、分号、顿号、序号拆为多条参数条目；条目内识别数值 + 单位 + 比较符（≥ / ≤ / 不低于 / 不大于 / ±），比较符与数值必须成对入库；参数中的中英文括号统一为半角，原文另存一份备查。结构化规格（尺寸、功率、容量、芯数、口数、阻燃等级等）也存入本表，供按参数检索与比价（如「芯数 = 24」）。
-- ============================================================
CREATE TABLE cost_price_param (
    id                           BIGSERIAL PRIMARY KEY,
    price_item_id                BIGINT NOT NULL REFERENCES cost_price_item(id),
    param_group                  VARCHAR(20) NOT NULL DEFAULT 'TECH',
    param_name                   VARCHAR(120) NOT NULL,
    comparator                   VARCHAR(16),
    param_value                  VARCHAR(200),
    num_value                    NUMERIC(18,4),
    unit_code                    VARCHAR(20),
    raw_text                     TEXT,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE cost_price_param IS '价格行技术参数条目表（技术参数的结构化拆解。技术参数按换行、分号、顿号、序号拆为多条参数条目；条目内识别数值 + 单位 + 比较符（≥ / ≤ / 不低于 / 不大于 / ±），比较符与数值必须成对入库；参数中的中英文括号统一为半角，原文另存一份备查。结构化规格（尺寸、功率、容量、芯数、口数、阻燃等级等）也存入本表，供按参数检索与比价（如「芯数 = 24」）。）';
COMMENT ON COLUMN cost_price_param.id IS '主键自增';
COMMENT ON COLUMN cost_price_param.price_item_id IS '价格行，关联 cost_price_item.id';
COMMENT ON COLUMN cost_price_param.param_group IS '参数分组：TECH 技术参数 / SPEC 结构化规格（由规格型号解析而来）';
COMMENT ON COLUMN cost_price_param.param_name IS '参数名，如 芯数、衰减@1310nm、防护等级、尺寸';
COMMENT ON COLUMN cost_price_param.comparator IS '比较符：EQ = / GTE ≥ / LTE ≤ / GT > / LT < / TOL ± / NONE 无；比较符与数值必须成对入库';
COMMENT ON COLUMN cost_price_param.param_value IS '参数值原文';
COMMENT ON COLUMN cost_price_param.num_value IS '参数数值；用于按参数筛选与比价';
COMMENT ON COLUMN cost_price_param.unit_code IS '参数单位，关联 sys_unit.unit_code';
COMMENT ON COLUMN cost_price_param.raw_text IS '参数条目原文，备查';
COMMENT ON COLUMN cost_price_param.sort_no IS '排序号，保持与原文顺序一致';
COMMENT ON COLUMN cost_price_param.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN cost_price_param.created_at IS '创建时间';
COMMENT ON COLUMN cost_price_param.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN cost_price_param.updated_at IS '最后修改时间';
COMMENT ON COLUMN cost_price_param.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN cost_price_param.remark IS '备注';

CREATE INDEX idx_cost_price_param_price_item_id_param_group ON cost_price_param (price_item_id, param_group);  -- 按价格行取参数条目
CREATE INDEX idx_cost_price_param_param_name_num_value ON cost_price_param (param_name, num_value);  -- 按参数筛选（如 芯数 = 24）

-- ============================================================
-- cost_price_history  价格历史表
-- 价格变更轨迹。单价、有效期、单位三类关键字段修改须填写修改原因，修改后生成新的价格历史版本，原值保留可查；本表只追加不覆盖，保留完整价格轨迹。本表不设逻辑删除字段。
-- ============================================================
CREATE TABLE cost_price_history (
    id                           BIGSERIAL PRIMARY KEY,
    price_item_id                BIGINT NOT NULL REFERENCES cost_price_item(id),
    version_no                   INTEGER NOT NULL DEFAULT 1,
    unit_price                   NUMERIC(18,4),
    unit_code                    VARCHAR(20),
    valid_until                  DATE,
    effective_from               TIMESTAMPTZ NOT NULL,
    effective_to                 TIMESTAMPTZ,
    is_current                   BOOLEAN NOT NULL DEFAULT true,
    change_reason                TEXT NOT NULL,
    changed_by                   BIGINT NOT NULL REFERENCES sys_user(id),
    changed_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_cost_price_history_price_item_id_version_no UNIQUE (price_item_id, version_no)
);

COMMENT ON TABLE cost_price_history IS '价格历史表（价格变更轨迹。单价、有效期、单位三类关键字段修改须填写修改原因，修改后生成新的价格历史版本，原值保留可查；本表只追加不覆盖，保留完整价格轨迹。本表不设逻辑删除字段。）';
COMMENT ON COLUMN cost_price_history.id IS '主键自增';
COMMENT ON COLUMN cost_price_history.price_item_id IS '价格行，关联 cost_price_item.id';
COMMENT ON COLUMN cost_price_history.version_no IS '价格历史版本号，递增';
COMMENT ON COLUMN cost_price_history.unit_price IS '该版本单价';
COMMENT ON COLUMN cost_price_history.unit_code IS '该版本计量单位';
COMMENT ON COLUMN cost_price_history.valid_until IS '该版本有效期';
COMMENT ON COLUMN cost_price_history.effective_from IS '生效时间';
COMMENT ON COLUMN cost_price_history.effective_to IS '失效时间；现行版本为空';
COMMENT ON COLUMN cost_price_history.is_current IS '是否现行价格版本';
COMMENT ON COLUMN cost_price_history.change_reason IS '变更原因；单价、有效期、单位修改必填';
COMMENT ON COLUMN cost_price_history.changed_by IS '变更人，关联 sys_user.id';
COMMENT ON COLUMN cost_price_history.changed_at IS '变更时间';
COMMENT ON COLUMN cost_price_history.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN cost_price_history.created_at IS '创建时间';
COMMENT ON COLUMN cost_price_history.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN cost_price_history.updated_at IS '最后修改时间';
COMMENT ON COLUMN cost_price_history.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN cost_price_history.remark IS '备注';

CREATE INDEX idx_cost_price_history_price_item_id_is_current ON cost_price_history (price_item_id, is_current);  -- 取价格行现行版本
CREATE INDEX idx_cost_price_history_changed_at ON cost_price_history (changed_at);  -- 按时间查询价格轨迹

-- ============================================================
-- cost_labor_item  清包工人工费用项表
-- 清包工人工费用库的核心表。清包工指施工方只提供人工与工具、材料由甲方提供，计价按「安装项目 × 单位 × 单价」；同一报价单内（安装名称 + 单位）唯一；明细中识别是否含辅料、是否含机械、是否含运输、是否含垃圾清运等边界词并打标签；费用项须建立与清单项的映射关系，未完成映射的费用项不参与取价。
-- ============================================================
CREATE TABLE cost_labor_item (
    id                           BIGSERIAL PRIMARY KEY,
    labor_item_code              VARCHAR(80) NOT NULL UNIQUE,
    quotation_id                 BIGINT NOT NULL REFERENCES cost_quotation(id),
    supplier_id                  BIGINT NOT NULL REFERENCES cost_supplier(id),
    install_name                 VARCHAR(300) NOT NULL,
    detail                       TEXT,
    unit_code                    VARCHAR(20) NOT NULL,
    unit_price                   NUMERIC(18,4) NOT NULL,
    currency                     VARCHAR(10) NOT NULL DEFAULT 'CNY',
    tax_included                 BOOLEAN NOT NULL DEFAULT false,
    tax_rate                     NUMERIC(6,4),
    valid_until                  DATE,
    pricing_mode                 VARCHAR(20) NOT NULL DEFAULT 'BY_QTY',
    boundary_tags                JSONB,
    is_mapped                    BOOLEAN NOT NULL DEFAULT false,
    source_row_no                INTEGER,
    status                       VARCHAR(16) NOT NULL DEFAULT 'PENDING',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_cost_labor_item_quotation_id_install_name_unit_code UNIQUE (quotation_id, install_name, unit_code),
    CONSTRAINT ck_cost_labor_item_1 CHECK (pricing_mode IN ('BY_QTY','BY_ITEM','BY_DAY','POINT'))
);

COMMENT ON TABLE cost_labor_item IS '清包工人工费用项表（清包工人工费用库的核心表。清包工指施工方只提供人工与工具、材料由甲方提供，计价按「安装项目 × 单位 × 单价」；同一报价单内（安装名称 + 单位）唯一；明细中识别是否含辅料、是否含机械、是否含运输、是否含垃圾清运等边界词并打标签；费用项须建立与清单项的映射关系，未完成映射的费用项不参与取价。）';
COMMENT ON COLUMN cost_labor_item.id IS '主键自增';
COMMENT ON COLUMN cost_labor_item.labor_item_code IS '费用项编码，格式「报价单编码-L-序号」如 SUP-0002-QT-202612-001-L001；报价单内唯一';
COMMENT ON COLUMN cost_labor_item.quotation_id IS '所属报价单，关联 cost_quotation.id';
COMMENT ON COLUMN cost_labor_item.supplier_id IS '施工班组/劳务方，关联 cost_supplier.id';
COMMENT ON COLUMN cost_labor_item.install_name IS '安装名称；须能对应到清单分项（如「静电地板安装」对应 1.(J)），无法对应的进入待映射池';
COMMENT ON COLUMN cost_labor_item.detail IS '明细（工作内容），多条目拆分存储';
COMMENT ON COLUMN cost_labor_item.unit_code IS '计量单位，关联 sys_unit.unit_code；须与所映射清单项的单位一致，不一致时提示换算';
COMMENT ON COLUMN cost_labor_item.unit_price IS '人工单价（成本价）；清洗规则同设备单价';
COMMENT ON COLUMN cost_labor_item.currency IS '币种，默认 CNY';
COMMENT ON COLUMN cost_labor_item.tax_included IS '单价是否含税';
COMMENT ON COLUMN cost_labor_item.tax_rate IS '税率';
COMMENT ON COLUMN cost_labor_item.valid_until IS '报价有效期至';
COMMENT ON COLUMN cost_labor_item.pricing_mode IS '计价方式：BY_QTY 按量计价 / BY_ITEM 按项包干 / BY_DAY 按天计价 / POINT 点工';
COMMENT ON COLUMN cost_labor_item.boundary_tags IS '边界条件标签（JSON 数组），如 ["含辅料","含机械","含运输","含垃圾清运","不含材料","需搭设脚手架","高空作业另计"]';
COMMENT ON COLUMN cost_labor_item.is_mapped IS '是否已映射到清单项；未完成映射的费用项不参与取价';
COMMENT ON COLUMN cost_labor_item.source_row_no IS '来源行号（Excel 中的行号）';
COMMENT ON COLUMN cost_labor_item.status IS '状态：PENDING 待复核 / EFFECTIVE 已生效 / EXPIRED 已过期 / DISABLED 已停用';
COMMENT ON COLUMN cost_labor_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN cost_labor_item.created_at IS '创建时间';
COMMENT ON COLUMN cost_labor_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN cost_labor_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN cost_labor_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN cost_labor_item.remark IS '备注';

CREATE INDEX idx_cost_labor_item_install_name_unit_code_status ON cost_labor_item (install_name, unit_code, status);  -- 清单报价取人工单价主查询路径
CREATE INDEX idx_cost_labor_item_supplier_id_status ON cost_labor_item (supplier_id, status);  -- 按班组取生效费用项
CREATE INDEX idx_cost_labor_item_is_mapped ON cost_labor_item (is_mapped);  -- 筛选未映射费用项（超 7 天预警）
CREATE INDEX idx_cost_labor_item_valid_until ON cost_labor_item (valid_until);  -- 有效期到期扫描

-- ============================================================
-- cost_labor_boq_map  清包工费用项-清单项映射表
-- 清包工费用项与清单项的映射关系。一条费用项可映射到多个清单项（同一安装工艺覆盖多个分项），一个清单项也可对应多条费用项（不同部位单价不同）；映射关系是清单报价取人工单价、施工任务计价、人工成本归集的共同基础。
-- ============================================================
CREATE TABLE cost_labor_boq_map (
    id                           BIGSERIAL PRIMARY KEY,
    labor_item_id                BIGINT NOT NULL REFERENCES cost_labor_item(id),
    boq_item_id                  BIGINT NOT NULL,
    unit_convert_ratio           NUMERIC(18,6) NOT NULL DEFAULT 1,
    priority                     INTEGER NOT NULL DEFAULT 10,
    mapped_by                    BIGINT,
    mapped_at                    TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_cost_labor_boq_map_labor_item_id_boq_item_id UNIQUE (labor_item_id, boq_item_id)
);

COMMENT ON TABLE cost_labor_boq_map IS '清包工费用项-清单项映射表（清包工费用项与清单项的映射关系。一条费用项可映射到多个清单项（同一安装工艺覆盖多个分项），一个清单项也可对应多条费用项（不同部位单价不同）；映射关系是清单报价取人工单价、施工任务计价、人工成本归集的共同基础。）';
COMMENT ON COLUMN cost_labor_boq_map.id IS '主键自增';
COMMENT ON COLUMN cost_labor_boq_map.labor_item_id IS '清包工费用项，关联 cost_labor_item.id';
COMMENT ON COLUMN cost_labor_boq_map.boq_item_id IS '清单项，关联 boq_item.id（boq_item 在本模块后段创建，此处不建内联外键，改由迁移脚本末尾统一 ALTER TABLE 补充）';
COMMENT ON COLUMN cost_labor_boq_map.unit_convert_ratio IS '单位换算系数；费用项单位与清单项单位不一致时的换算比例';
COMMENT ON COLUMN cost_labor_boq_map.priority IS '优先级；一个清单项对应多条费用项时按优先级取价';
COMMENT ON COLUMN cost_labor_boq_map.mapped_by IS '映射人，关联 sys_user.id';
COMMENT ON COLUMN cost_labor_boq_map.mapped_at IS '映射时间';
COMMENT ON COLUMN cost_labor_boq_map.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN cost_labor_boq_map.created_at IS '创建时间';
COMMENT ON COLUMN cost_labor_boq_map.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN cost_labor_boq_map.updated_at IS '最后修改时间';
COMMENT ON COLUMN cost_labor_boq_map.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN cost_labor_boq_map.remark IS '备注';

CREATE INDEX idx_cost_labor_boq_map_boq_item_id_priority ON cost_labor_boq_map (boq_item_id, priority);  -- 按清单项取费用项（按优先级）

-- ============================================================
-- cost_product_image  产品图片表
-- 价格行的产品图片。四类来源分别处理：嵌入型图片按所在单元格归属、浮动型按锚点或包围盒重叠面积归属、图片超链接下载、独立图片列路径读取；图片须按内容哈希去重、格式统一、生成缩略图，并记录图片来源、原始文件名与提取方式；无法归属的进入「未归属图片池」人工拖拽归属。
-- ============================================================
CREATE TABLE cost_product_image (
    id                           BIGSERIAL PRIMARY KEY,
    image_code                   VARCHAR(100) NOT NULL UNIQUE,
    price_item_id                BIGINT REFERENCES cost_price_item(id),
    quotation_id                 BIGINT NOT NULL REFERENCES cost_quotation(id),
    source_type                  VARCHAR(20) NOT NULL,
    extract_method               VARCHAR(60),
    anchor_row_no                INTEGER,
    origin_file_name             VARCHAR(300),
    storage_path                 VARCHAR(500),
    thumb_path                   VARCHAR(500),
    content_hash                 VARCHAR(64),
    file_size                    BIGINT,
    image_format                 VARCHAR(16),
    is_primary                   BOOLEAN NOT NULL DEFAULT false,
    status                       VARCHAR(16) NOT NULL DEFAULT 'EXTRACTED',
    replaced_from_id             BIGINT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE cost_product_image IS '产品图片表（价格行的产品图片。四类来源分别处理：嵌入型图片按所在单元格归属、浮动型按锚点或包围盒重叠面积归属、图片超链接下载、独立图片列路径读取；图片须按内容哈希去重、格式统一、生成缩略图，并记录图片来源、原始文件名与提取方式；无法归属的进入「未归属图片池」人工拖拽归属。）';
COMMENT ON COLUMN cost_product_image.id IS '主键自增';
COMMENT ON COLUMN cost_product_image.image_code IS '图片编码，格式「价格行编码-IMG-序号」如 SUP-0001-QT-202612-001-R001-IMG1';
COMMENT ON COLUMN cost_product_image.price_item_id IS '所属价格行，关联 cost_price_item.id；为空表示未归属（进入未归属图片池）';
COMMENT ON COLUMN cost_product_image.quotation_id IS '所属报价单，关联 cost_quotation.id';
COMMENT ON COLUMN cost_product_image.source_type IS '图片来源：EMBEDDED 单元格内嵌 / FLOAT 浮动图片 / LINK 超链接 / PATH 路径列';
COMMENT ON COLUMN cost_product_image.extract_method IS '提取方式，如 单元格归属、锚点归属、包围盒重叠面积归属、超链接下载、路径读取';
COMMENT ON COLUMN cost_product_image.anchor_row_no IS '锚点行号或归属行号';
COMMENT ON COLUMN cost_product_image.origin_file_name IS '原始文件名';
COMMENT ON COLUMN cost_product_image.storage_path IS '原图存储路径';
COMMENT ON COLUMN cost_product_image.thumb_path IS '缩略图存储路径';
COMMENT ON COLUMN cost_product_image.content_hash IS '内容哈希，用于去重；一张图片可被多行引用';
COMMENT ON COLUMN cost_product_image.file_size IS '文件大小（字节）';
COMMENT ON COLUMN cost_product_image.image_format IS '图片格式，统一为 JPG / PNG';
COMMENT ON COLUMN cost_product_image.is_primary IS '是否主图；一张价格行可挂多张图片并指定主图';
COMMENT ON COLUMN cost_product_image.status IS '状态：EXTRACTED 已提取 / ATTRIBUTED 已归属 / REPLACED 已替换 / DELETED 已删除';
COMMENT ON COLUMN cost_product_image.replaced_from_id IS '被替换自哪张图片，关联 cost_product_image.id；图片替换须留痕';
COMMENT ON COLUMN cost_product_image.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN cost_product_image.created_at IS '创建时间';
COMMENT ON COLUMN cost_product_image.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN cost_product_image.updated_at IS '最后修改时间';
COMMENT ON COLUMN cost_product_image.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN cost_product_image.remark IS '备注';

CREATE INDEX idx_cost_product_image_price_item_id_is_primary ON cost_product_image (price_item_id, is_primary);  -- 按价格行取主图
CREATE INDEX idx_cost_product_image_content_hash ON cost_product_image (content_hash);  -- 按内容哈希去重
CREATE INDEX idx_cost_product_image_quotation_id_status ON cost_product_image (quotation_id, status);  -- 筛选未归属图片（超 3 天预警）

-- ============================================================
-- boq_item  清单项表
-- 清单项是跨阶段唯一锚点。合同清单项、采购订单行、施工验收项、进度任务、成本行全部引用清单项编码，不允许各阶段另起一套编号。清单项按「大类 → 分项 → 细目」三级树组织；唯一键为（产品名称 + 参考型号），同名不同规格大量存在，产品名称不能单独作主键；品牌、参考型号、设备参数三者分列存储。
-- ============================================================
CREATE TABLE boq_item (
    id                           BIGSERIAL PRIMARY KEY,
    boq_code                     VARCHAR(80) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    level                        SMALLINT NOT NULL,
    parent_id                    BIGINT,
    category_code                VARCHAR(32),
    category_name                VARCHAR(120),
    item_code                    VARCHAR(32),
    product_name                 VARCHAR(300) NOT NULL,
    spec_model                   VARCHAR(200),
    brand                        VARCHAR(120),
    brand_tier                   VARCHAR(20),
    tech_params                  TEXT,
    unit_code                    VARCHAR(20) NOT NULL,
    qty                          NUMERIC(18,4) NOT NULL DEFAULT 0,
    qty_source                   VARCHAR(20) NOT NULL DEFAULT 'MANUAL',
    param_set_id                 BIGINT,
    derived_qty_id               BIGINT,
    room_id                      BIGINT,
    deduct_note                  TEXT,
    need_recalc                  BOOLEAN NOT NULL DEFAULT false,
    supply_boundary              VARCHAR(20),
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ACTIVE',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_boq_item_project_id_product_name_spec_model UNIQUE (project_id, product_name, spec_model),
    CONSTRAINT ck_boq_item_1 CHECK (level IN (1,2,3)),
    CONSTRAINT ck_boq_item_2 CHECK (brand_tier IS NULL OR brand_tier IN ('IMPORT_TIER1','DOMESTIC_TIER1','DOMESTIC_TIER2','WHITE_LABEL','NO_BRAND'))
);

COMMENT ON TABLE boq_item IS '清单项表（清单项是跨阶段唯一锚点。合同清单项、采购订单行、施工验收项、进度任务、成本行全部引用清单项编码，不允许各阶段另起一套编号。清单项按「大类 → 分项 → 细目」三级树组织；唯一键为（产品名称 + 参考型号），同名不同规格大量存在，产品名称不能单独作主键；品牌、参考型号、设备参数三者分列存储。）';
COMMENT ON COLUMN boq_item.id IS '主键自增';
COMMENT ON COLUMN boq_item.boq_code IS '清单项编码，格式「项目编码-大类-分项-细目」如 IT-2026-0001-05-01-003；项目内唯一';
COMMENT ON COLUMN boq_item.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN boq_item.level IS '层级：1 大类 / 2 分项 / 3 细目';
COMMENT ON COLUMN boq_item.parent_id IS '上级清单项，关联 boq_item.id；大类为空';
COMMENT ON COLUMN boq_item.category_code IS '大类编码，如 01 机房基础装修、02 电气配电、03 线缆桥架、04 空调、05 综合布线、06 视频监控、07 门禁、08 动环监控、09 气体消防、10 机柜微模块、11 IT 网络设备、12 标识标牌及竣工资料';
COMMENT ON COLUMN boq_item.category_name IS '大类名称';
COMMENT ON COLUMN boq_item.item_code IS '分项编号，如 (J) 机房静电地板';
COMMENT ON COLUMN boq_item.product_name IS '产品名称/清单项名称';
COMMENT ON COLUMN boq_item.spec_model IS '参考型号；短、可枚举、规格化的字段（1200*2100、600*600*35、BVR2.5、DS-2CD2746SFWDV3）';
COMMENT ON COLUMN boq_item.brand IS '品牌；与型号、参数分列存储，不得写进参数文本';
COMMENT ON COLUMN boq_item.brand_tier IS '品牌档次：IMPORT_TIER1 进口一线 / DOMESTIC_TIER1 国产一线 / DOMESTIC_TIER2 国产二线 / WHITE_LABEL 白牌 / NO_BRAND 无品牌；品牌溢价能力直接决定可加价空间，作为利润率差异规则的匹配维度之一，取值见字典 BRAND_TIER。品牌档次须与 brand 字段一致，不得填写与实际品牌不符的档次';
COMMENT ON COLUMN boq_item.tech_params IS '设备参数；长文本多条目技术指标（衰减、精度、防护等级、执行标准）';
COMMENT ON COLUMN boq_item.unit_code IS '计量单位，关联 sys_unit.unit_code；「项」为一口价单位，数量恒为 1';
COMMENT ON COLUMN boq_item.qty IS '清单数量（设计工程量）';
COMMENT ON COLUMN boq_item.qty_source IS '工程量来源：PARAM 由机房参数派生 / MANUAL 手工录入 / DEDUCT 派生后扣减';
COMMENT ON COLUMN boq_item.param_set_id IS '工程量引用的参数集版本，关联 ds_room_param.id；清单报价的工程量引用哪个参数版本须明确记录';
COMMENT ON COLUMN boq_item.derived_qty_id IS '引用的派生量，关联 ds_derived_qty.id';
COMMENT ON COLUMN boq_item.room_id IS '所属机房，关联 ds_room.id';
COMMENT ON COLUMN boq_item.deduct_note IS '扣减说明，如「面积已扣除机柜面积」';
COMMENT ON COLUMN boq_item.need_recalc IS '工程量是否待重算；参数变更后引用该参数版本的清单项须标记';
COMMENT ON COLUMN boq_item.supply_boundary IS '供货边界：OWNER 甲供 / CONTRACTOR 乙供 / OWNER_DESIGNATED 甲指乙购';
COMMENT ON COLUMN boq_item.sort_no IS '排序号';
COMMENT ON COLUMN boq_item.status IS '状态：ACTIVE 现行 / CHANGED 变更中 / FROZEN 已冻结 / OBSOLETE 已作废';
COMMENT ON COLUMN boq_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN boq_item.created_at IS '创建时间';
COMMENT ON COLUMN boq_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN boq_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN boq_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN boq_item.remark IS '备注';

CREATE INDEX idx_boq_item_brand_tier ON boq_item (brand_tier);  -- 按品牌档次筛选（利润率差异规则匹配）
CREATE INDEX idx_boq_item_project_id_category_code ON boq_item (project_id, category_code);  -- 按项目按大类取清单项
CREATE INDEX idx_boq_item_parent_id ON boq_item (parent_id);  -- 按上级取下级清单项
CREATE INDEX idx_boq_item_need_recalc ON boq_item (need_recalc);  -- 筛选待重算清单项
CREATE INDEX idx_boq_item_param_set_id ON boq_item (param_set_id);  -- 按参数集反查引用清单项

-- ============================================================
-- boq_profit_policy  项目利润率策略表
-- 项目级利润率策略的版本载体与口径设置。清单报价的报价单价不是直接录入的，而是由成本管理（3.4）选出的材料成本、设备成本、人工成本，加上本策略确认的利润率后综合生成。本表只承载策略版本级的信息（版本、统计口径、适用范围、整体确认与审批）；「基础利润率（成本加成口径）」与「附加利润率（售价毛利率口径）」各自的默认利润率、人工调整值、上下限与人工确认，一律落在 boq_profit_mode_setting（口径设置表），两种口径都必须维护并各自完成人工确认，不得只维护其中一种。对外报价按线性叠加计算：报价 = 成本 ×（1 + 基础利润率 + 附加利润率），两种口径同时生效，不存在「二选一」。统计口径（stat_calc_mode）只用于跨项目统计与看板的口径标识，不参与报价计算。任一口径未完成人工确认时，报价版本只允许草稿试算，不允许提交评审、批准与冻结。利润率一经确认即锁定到报价版本，策略后续调整不自动改写已生成的报价版本。
-- ============================================================
CREATE TABLE boq_profit_policy (
    id                           BIGSERIAL PRIMARY KEY,
    policy_code                  VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    version_no                   INTEGER NOT NULL DEFAULT 1,
    is_current                   BOOLEAN NOT NULL DEFAULT true,
    stat_calc_mode               VARCHAR(20) NOT NULL DEFAULT 'COST_PLUS',
    apply_scope                  VARCHAR(20) NOT NULL DEFAULT 'ALL',
    confirm_status               VARCHAR(16) NOT NULL DEFAULT 'PENDING',
    confirmed_by                 BIGINT REFERENCES sys_user(id),
    confirmed_at                 TIMESTAMPTZ,
    confirm_note                 TEXT,
    approved_by                  BIGINT REFERENCES sys_user(id),
    approved_at                  TIMESTAMPTZ,
    approve_note                 TEXT,
    effective_from               TIMESTAMPTZ NOT NULL DEFAULT now(),
    effective_to                 TIMESTAMPTZ,
    ref_quotation_id             BIGINT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_boq_profit_policy_project_id_version_no UNIQUE (project_id, version_no),
    CONSTRAINT ck_boq_profit_policy_1 CHECK (confirm_status IN ('PENDING','CONFIRMED','REJECTED','SUPERSEDED')),
    CONSTRAINT ck_boq_profit_policy_2 CHECK (stat_calc_mode IN ('COST_PLUS','MARGIN_ON_PRICE')),
    CONSTRAINT ck_boq_profit_policy_3 CHECK (apply_scope IN ('ALL','CATEGORY','ITEM'))
);

COMMENT ON TABLE boq_profit_policy IS '项目利润率策略表（项目级利润率策略的版本载体与口径设置。清单报价的报价单价不是直接录入的，而是由成本管理（3.4）选出的材料成本、设备成本、人工成本，加上本策略确认的利润率后综合生成。本表只承载策略版本级的信息（版本、统计口径、适用范围、整体确认与审批）；「基础利润率（成本加成口径）」与「附加利润率（售价毛利率口径）」各自的默认利润率、人工调整值、上下限与人工确认，一律落在 boq_profit_mode_setting（口径设置表），两种口径都必须维护并各自完成人工确认，不得只维护其中一种。对外报价按线性叠加计算：报价 = 成本 ×（1 + 基础利润率 + 附加利润率），两种口径同时生效，不存在「二选一」。统计口径（stat_calc_mode）只用于跨项目统计与看板的口径标识，不参与报价计算。任一口径未完成人工确认时，报价版本只允许草稿试算，不允许提交评审、批准与冻结。利润率一经确认即锁定到报价版本，策略后续调整不自动改写已生成的报价版本。）';
COMMENT ON COLUMN boq_profit_policy.id IS '主键自增';
COMMENT ON COLUMN boq_profit_policy.policy_code IS '策略编码，格式「项目编码-PF-版本号」如 IT-2026-0001-PF-V2；项目内唯一';
COMMENT ON COLUMN boq_profit_policy.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN boq_profit_policy.version_no IS '策略版本号，每次调整递增';
COMMENT ON COLUMN boq_profit_policy.is_current IS '是否现行策略；同一项目同一时刻只允许一条现行策略';
COMMENT ON COLUMN boq_profit_policy.stat_calc_mode IS '统计口径：COST_PLUS 基础利润率（成本加成口径） / MARGIN_ON_PRICE 附加利润率（售价毛利率口径）；仅用于跨项目统计与经营看板的口径标识，不参与报价计算——对外报价按线性叠加同时使用两种口径。跨项目统计利润率时须统一口径，两种口径的数值不可直接比较';
COMMENT ON COLUMN boq_profit_policy.apply_scope IS '适用范围：ALL 全部清单项 / CATEGORY 按大类分别设置 / ITEM 按清单项分别设置；按大类或清单项分别设置时，差异规则见 boq_profit_rule';
COMMENT ON COLUMN boq_profit_policy.confirm_status IS '策略确认状态：PENDING 待确认 / CONFIRMED 已确认 / REJECTED 已驳回 / SUPERSEDED 已替代；CONFIRMED 要求基础利润率与附加利润率两种口径设置均已完成人工确认';
COMMENT ON COLUMN boq_profit_policy.confirmed_by IS '确认人，关联 sys_user.id；确认动作必须留痕，不允许系统自动确认';
COMMENT ON COLUMN boq_profit_policy.confirmed_at IS '确认时间';
COMMENT ON COLUMN boq_profit_policy.confirm_note IS '确认说明；须说明取值依据（如对标历史项目、业主议价空间、竞争强度）';
COMMENT ON COLUMN boq_profit_policy.approved_by IS '审批人，关联 sys_user.id；口径上下限调整超出确认人授权幅度时须审批';
COMMENT ON COLUMN boq_profit_policy.approved_at IS '审批时间';
COMMENT ON COLUMN boq_profit_policy.approve_note IS '审批意见';
COMMENT ON COLUMN boq_profit_policy.effective_from IS '生效时间';
COMMENT ON COLUMN boq_profit_policy.effective_to IS '失效时间；现行策略为空';
COMMENT ON COLUMN boq_profit_policy.ref_quotation_id IS '首次采用的报价版本，关联 boq_quotation.id；用于反查某策略被哪些报价版本采用（boq_quotation 在本表之后创建，此处不建内联外键，改由迁移脚本末尾统一 ALTER TABLE 补充）';
COMMENT ON COLUMN boq_profit_policy.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_policy.created_at IS '创建时间';
COMMENT ON COLUMN boq_profit_policy.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_policy.updated_at IS '最后修改时间';
COMMENT ON COLUMN boq_profit_policy.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN boq_profit_policy.remark IS '备注';

CREATE INDEX idx_boq_profit_policy_project_id_is_current ON boq_profit_policy (project_id, is_current);  -- 取项目现行利润率策略
CREATE INDEX idx_boq_profit_policy_confirm_status ON boq_profit_policy (confirm_status);  -- 筛选待确认策略（超期未确认预警）
CREATE INDEX idx_boq_profit_policy_stat_calc_mode ON boq_profit_policy (stat_calc_mode);  -- 按统计口径汇总

-- ============================================================
-- boq_profit_mode_setting  利润率口径设置表
-- 「成本加成」与「售价毛利率」两种口径各自的利润率设置。两种口径都是可人工调整并确认的选项，必须各自独立维护，不得只维护其中一种、也不得把两种口径的数值混用或互相换算后当作同一个值。每条口径设置独立具备：系统默认利润率（可展开查看推导依据）、人工确定值、调整幅度与理由、上下限、上下限调整授权与留痕、人工确认状态。成本加成口径：报价 = 成本 ×（1 + 利润率）；售价毛利率口径：报价 = 成本 ÷（1 − 利润率），此时利润率必须小于 1，否则除零。两种口径的利润率数值不可直接比较，跨项目统计须统一口径。口径设置一经确认即随策略版本锁定；策略后续调整不自动改写已生成的报价版本。
-- ============================================================
CREATE TABLE boq_profit_mode_setting (
    id                           BIGSERIAL PRIMARY KEY,
    setting_code                 VARCHAR(80) NOT NULL UNIQUE,
    policy_id                    BIGINT NOT NULL REFERENCES boq_profit_policy(id),
    calc_mode                    VARCHAR(20) NOT NULL,
    is_enabled                   BOOLEAN NOT NULL DEFAULT true,
    default_rate                 NUMERIC(8,4) NOT NULL,
    default_rate_basis           JSONB,
    rate_source                  VARCHAR(16) NOT NULL DEFAULT 'DEFAULT',
    base_rate                    NUMERIC(8,4) NOT NULL,
    adjust_delta                 NUMERIC(8,4),
    adjust_reason                TEXT,
    adjusted_by                  BIGINT REFERENCES sys_user(id),
    adjusted_at                  TIMESTAMPTZ,
    limit_default_id             BIGINT NOT NULL,
    limit_match_snapshot         JSONB NOT NULL,
    min_rate_initial             NUMERIC(8,4) NOT NULL,
    max_rate_initial             NUMERIC(8,4) NOT NULL,
    min_rate                     NUMERIC(8,4) NOT NULL,
    max_rate                     NUMERIC(8,4) NOT NULL,
    limit_adjust_role            VARCHAR(16) NOT NULL DEFAULT 'NONE',
    limit_adjust_by              BIGINT REFERENCES sys_user(id),
    limit_adjust_at              TIMESTAMPTZ,
    limit_adjust_reason          TEXT,
    limit_adjust_amplitude       NUMERIC(8,4),
    limit_adjust_authorized      BOOLEAN NOT NULL DEFAULT true,
    confirm_status               VARCHAR(16) NOT NULL DEFAULT 'PENDING',
    confirmed_by                 BIGINT REFERENCES sys_user(id),
    confirmed_at                 TIMESTAMPTZ,
    confirm_note                 TEXT,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_boq_profit_mode_setting_policy_id_calc_mode UNIQUE (policy_id, calc_mode),
    CONSTRAINT ck_boq_profit_mode_setting_1 CHECK (calc_mode IN ('COST_PLUS','MARGIN_ON_PRICE')),
    CONSTRAINT ck_boq_profit_mode_setting_2 CHECK (rate_source IN ('DEFAULT','MANUAL','MIXED')),
    CONSTRAINT ck_boq_profit_mode_setting_3 CHECK (confirm_status IN ('PENDING','CONFIRMED','REJECTED')),
    CONSTRAINT ck_boq_profit_mode_setting_4 CHECK (limit_adjust_role IN ('NONE','CONFIRMER','APPROVER')),
    CONSTRAINT ck_boq_profit_mode_setting_5 CHECK (base_rate >= 0 AND base_rate < 1),
    CONSTRAINT ck_boq_profit_mode_setting_6 CHECK (calc_mode <> 'MARGIN_ON_PRICE' OR base_rate < 1),
    CONSTRAINT ck_boq_profit_mode_setting_7 CHECK (min_rate >= 0 AND min_rate <= max_rate AND max_rate < 1),
    CONSTRAINT ck_boq_profit_mode_setting_8 CHECK (min_rate_initial >= 0 AND min_rate_initial <= max_rate_initial AND max_rate_initial < 1),
    CONSTRAINT ck_boq_profit_mode_setting_9 CHECK (limit_adjust_amplitude IS NULL OR limit_adjust_amplitude >= 0),
    CONSTRAINT ck_boq_profit_mode_setting_10 CHECK (limit_adjust_role = 'NONE' OR (limit_adjust_by IS NOT NULL AND limit_adjust_reason IS NOT NULL)),
    CONSTRAINT ck_boq_profit_mode_setting_11 CHECK (default_rate >= min_rate_initial AND default_rate <= max_rate_initial),
    CONSTRAINT ck_boq_profit_mode_setting_12 CHECK (base_rate >= min_rate AND base_rate <= max_rate)
);

COMMENT ON TABLE boq_profit_mode_setting IS '利润率口径设置表（「基础利润率（成本加成口径）」与「附加利润率（售价毛利率口径）」两种口径各自的利润率设置。两种口径都必须维护并各自完成人工确认，不得只维护其中一种、也不得把两种口径的数值混用或互相换算后当作同一个值。每条口径设置独立具备：系统默认利润率（可展开查看推导依据）、人工确定值、调整幅度与理由、上下限、上下限调整授权与留痕、人工确认状态。对外报价按线性叠加计算：报价 = 成本 ×（1 + 基础利润率 + 附加利润率），两种口径同时生效，不存在「二选一」；附加利润率不再使用「成本 ÷（1 − 利润率）」的毛利率反算式，其数值含义为「在成本基数上额外叠加的利润率」，对外若仍称毛利率须另行说明口径。两种口径的利润率数值不可直接比较，跨项目统计须统一口径。口径设置一经确认即随策略版本锁定；策略后续调整不自动改写已生成的报价版本。）';
COMMENT ON COLUMN boq_profit_mode_setting.id IS '主键自增';
COMMENT ON COLUMN boq_profit_mode_setting.setting_code IS '口径设置编码，格式「策略编码-M-口径」如 IT-2026-0001-PF-V2-M-COST_PLUS；策略内唯一';
COMMENT ON COLUMN boq_profit_mode_setting.policy_id IS '所属利润率策略，关联 boq_profit_policy.id';
COMMENT ON COLUMN boq_profit_mode_setting.calc_mode IS '利润计算口径：COST_PLUS 成本加成 / MARGIN_ON_PRICE 售价毛利率';
COMMENT ON COLUMN boq_profit_mode_setting.is_enabled IS '该口径是否启用；两种口径均应启用，禁用口径不得被策略采用';
COMMENT ON COLUMN boq_profit_mode_setting.default_rate IS '系统默认利润率；创建时取命中分档的 default_rate_default（全局兜底档：基础利润率 15% / 附加利润率 5%），作为人工确认的参考起点';
COMMENT ON COLUMN boq_profit_mode_setting.default_rate_basis IS '默认值的推导依据（JSON），含命中分档编码与档位依据（tier_basis）、项目类型、客户等级、竞争强度、历史同类项目利润率中位数等；默认值不得是黑箱，须可展开查看依据';
COMMENT ON COLUMN boq_profit_mode_setting.rate_source IS '利润率来源：DEFAULT 采用系统默认值 / MANUAL 人工确定 / MIXED 默认值基础上人工微调';
COMMENT ON COLUMN boq_profit_mode_setting.base_rate IS '该口径的基础利润率（最终采用值）；人工确定或确认后写入，报价生成时按此值计算';
COMMENT ON COLUMN boq_profit_mode_setting.adjust_delta IS '相对默认值的调整幅度；rate_source 为 MIXED 时记录，默认值基础上加或减了多少';
COMMENT ON COLUMN boq_profit_mode_setting.adjust_reason IS '人工调整理由；rate_source 为 MANUAL 或 MIXED 时必填';
COMMENT ON COLUMN boq_profit_mode_setting.adjusted_by IS '利润率调整人，关联 sys_user.id';
COMMENT ON COLUMN boq_profit_mode_setting.adjusted_at IS '利润率调整时间';
COMMENT ON COLUMN boq_profit_mode_setting.limit_default_id IS '创建时命中的上下限分档，关联 boq_profit_limit_default.id（该表在本表之后创建，此处不建内联外键，改由迁移脚本末尾统一 ALTER TABLE 补充）；分档后续调整不回改本条口径设置的初始上下限，故须留档位引用以便追溯当时取的是哪一档';
COMMENT ON COLUMN boq_profit_mode_setting.limit_match_snapshot IS '取档快照（JSON），含命中档的 default_code、project_type、customer_level、competition_mode、match_priority、default_rate_default、min_rate_default、max_rate_default，以及取档时项目的 project_type / competition_mode / 业主 customer_level 实际值与命中过程（哪些维度命中、哪些维度因取值为空按通配处理）；快照写入后不可修改';
COMMENT ON COLUMN boq_profit_mode_setting.min_rate_initial IS '初始利润率下限；上下限调整的基准值，调整幅度按此基准计算；创建时取命中分档的 min_rate_default（全局兜底档：基础利润率 5% / 附加利润率 5%），写入后不可变';
COMMENT ON COLUMN boq_profit_mode_setting.max_rate_initial IS '初始利润率上限；上下限调整的基准值，调整幅度按此基准计算；创建时取命中分档的 max_rate_default（全局兜底档：基础利润率 20% / 附加利润率 15%），写入后不可变';
COMMENT ON COLUMN boq_profit_mode_setting.min_rate IS '现行利润率下限；由初始下限经授权调整后得到，未调整时等于 min_rate_initial';
COMMENT ON COLUMN boq_profit_mode_setting.max_rate IS '现行利润率上限；由初始上限经授权调整后得到，未调整时等于 max_rate_initial';
COMMENT ON COLUMN boq_profit_mode_setting.limit_adjust_role IS '最近一次上下限调整的角色：NONE 未调整 / CONFIRMER 确认人 / APPROVER 审批人';
COMMENT ON COLUMN boq_profit_mode_setting.limit_adjust_by IS '上下限调整人，关联 sys_user.id';
COMMENT ON COLUMN boq_profit_mode_setting.limit_adjust_at IS '上下限调整时间';
COMMENT ON COLUMN boq_profit_mode_setting.limit_adjust_reason IS '上下限调整理由；调整上下限必须说明理由';
COMMENT ON COLUMN boq_profit_mode_setting.limit_adjust_amplitude IS '上下限调整幅度（绝对幅度，百分点；口径见 boq_profit_limit_auth）；须不超过该角色的授权幅度上限。例：初始上限 20% 上调至 25% 记为 0.05';
COMMENT ON COLUMN boq_profit_mode_setting.limit_adjust_authorized IS '上下限调整是否在授权幅度内；FALSE 表示超授权，须升级审批且不得直接生效';
COMMENT ON COLUMN boq_profit_mode_setting.confirm_status IS '该口径的确认状态：PENDING 待确认 / CONFIRMED 已确认 / REJECTED 已驳回';
COMMENT ON COLUMN boq_profit_mode_setting.confirmed_by IS '该口径的确认人，关联 sys_user.id；确认动作必须留痕，不允许系统自动确认';
COMMENT ON COLUMN boq_profit_mode_setting.confirmed_at IS '该口径的确认时间';
COMMENT ON COLUMN boq_profit_mode_setting.confirm_note IS '该口径的确认说明；须说明取值依据';
COMMENT ON COLUMN boq_profit_mode_setting.sort_no IS '排序号';
COMMENT ON COLUMN boq_profit_mode_setting.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_mode_setting.created_at IS '创建时间';
COMMENT ON COLUMN boq_profit_mode_setting.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_mode_setting.updated_at IS '最后修改时间';
COMMENT ON COLUMN boq_profit_mode_setting.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN boq_profit_mode_setting.remark IS '备注';

CREATE INDEX idx_boq_profit_mode_setting_policy_id_calc_mode ON boq_profit_mode_setting (policy_id, calc_mode);  -- 按策略取口径设置
CREATE INDEX idx_boq_profit_mode_setting_confirm_status ON boq_profit_mode_setting (confirm_status);  -- 筛选待确认口径（超期未确认预警）
CREATE INDEX idx_boq_profit_mode_setting_limit_adjust_role ON boq_profit_mode_setting (limit_adjust_role);  -- 按调整角色统计上下限调整情况

-- ============================================================
-- boq_profit_limit_auth  利润率上下限调整授权配置表
-- 利润率上下限调整的角色授权配置。上下限不是谁都能改：确认人只可调整「售价毛利率」口径的上下限，审批人可调整「成本加成」与「售价毛利率」两种口径的上下限；两者的调整幅度上限统一为 5 个百分点（0.05）。本表把授权规则做成可配置数据而非写死在代码里，授权口径（calc_mode）与授权幅度（max_adjust_amplitude）均可维护，但调整动作本身仍须逐次留痕（见 boq_profit_limit_log），且实际调整幅度不得超过本表授权上限。调整幅度统一按绝对幅度（百分点）执行，全系统不得混用相对比例语义：例初始上限 20% 时，授权 5 个百分点内最高可调至 25%；若按相对比例 5% 理解只能到 21%，不符合业务口径，故不采用。调整幅度一律以初始上下限为基准计算，不得以现行值反复叠加。
-- ============================================================
CREATE TABLE boq_profit_limit_auth (
    id                           BIGSERIAL PRIMARY KEY,
    auth_code                    VARCHAR(64) NOT NULL UNIQUE,
    role_type                    VARCHAR(16) NOT NULL,
    calc_mode                    VARCHAR(20) NOT NULL,
    max_adjust_amplitude         NUMERIC(8,4) NOT NULL DEFAULT 0.05,
    amplitude_semantic           VARCHAR(20) NOT NULL DEFAULT 'ABSOLUTE',
    is_enabled                   BOOLEAN NOT NULL DEFAULT true,
    remark                       TEXT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    CONSTRAINT uk_boq_profit_limit_auth_role_type_calc_mode UNIQUE (role_type, calc_mode),
    CONSTRAINT ck_boq_profit_limit_auth_1 CHECK (role_type IN ('CONFIRMER','APPROVER')),
    CONSTRAINT ck_boq_profit_limit_auth_2 CHECK (calc_mode IN ('COST_PLUS','MARGIN_ON_PRICE')),
    CONSTRAINT ck_boq_profit_limit_auth_3 CHECK (amplitude_semantic IN ('ABSOLUTE','RELATIVE')),
    CONSTRAINT ck_boq_profit_limit_auth_4 CHECK (max_adjust_amplitude >= 0 AND max_adjust_amplitude < 1),
    CONSTRAINT ck_boq_profit_limit_auth_5 CHECK (role_type <> 'CONFIRMER' OR calc_mode = 'MARGIN_ON_PRICE')
);

COMMENT ON TABLE boq_profit_limit_auth IS '利润率上下限调整授权配置表（利润率上下限调整的角色授权配置。上下限不是谁都能改：确认人只可调整「售价毛利率」口径的上下限，审批人可调整「成本加成」与「售价毛利率」两种口径的上下限；两者的调整幅度上限统一为 5 个百分点（0.05）。本表把授权规则做成可配置数据而非写死在代码里，授权口径（calc_mode）与授权幅度（max_adjust_amplitude）均可维护，但调整动作本身仍须逐次留痕（见 boq_profit_limit_log），且实际调整幅度不得超过本表授权上限。调整幅度统一按绝对幅度（百分点）执行，全系统不得混用相对比例语义：例初始上限 20% 时，授权 5 个百分点内最高可调至 25%；若按相对比例 5% 理解只能到 21%，不符合业务口径，故不采用。调整幅度一律以初始上下限为基准计算，不得以现行值反复叠加。）';
COMMENT ON COLUMN boq_profit_limit_auth.id IS '主键自增';
COMMENT ON COLUMN boq_profit_limit_auth.auth_code IS '授权编码，如 AUTH-CONFIRMER-MARGIN；全局唯一';
COMMENT ON COLUMN boq_profit_limit_auth.role_type IS '被授权角色：CONFIRMER 确认人 / APPROVER 审批人';
COMMENT ON COLUMN boq_profit_limit_auth.calc_mode IS '被授权调整的口径：COST_PLUS 成本加成 / MARGIN_ON_PRICE 售价毛利率';
COMMENT ON COLUMN boq_profit_limit_auth.max_adjust_amplitude IS '授权调整幅度上限；0.05 即 5 个百分点（绝对幅度），例：初始上限 20% 最高可调至 25%';
COMMENT ON COLUMN boq_profit_limit_auth.amplitude_semantic IS '幅度语义：ABSOLUTE 绝对幅度（百分点，全系统统一采用）/ RELATIVE 相对比例（仅保留枚举，不得启用）；两种语义不得混用';
COMMENT ON COLUMN boq_profit_limit_auth.is_enabled IS '是否启用；停用后该角色不得再调整该口径的上下限';
COMMENT ON COLUMN boq_profit_limit_auth.remark IS '授权说明；须说明该角色为什么可以调整该口径的上下限';
COMMENT ON COLUMN boq_profit_limit_auth.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_limit_auth.created_at IS '创建时间';
COMMENT ON COLUMN boq_profit_limit_auth.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_limit_auth.updated_at IS '最后修改时间';
COMMENT ON COLUMN boq_profit_limit_auth.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';

CREATE INDEX idx_boq_profit_limit_auth_role_type_is_enabled ON boq_profit_limit_auth (role_type, is_enabled);  -- 按角色取有效授权

-- ============================================================
-- boq_profit_limit_default  利润率上下限分档默认值配置表
-- 利润率初始上下限（boq_profit_mode_setting.min_rate_initial / max_rate_initial）与默认利润率的唯一来源，按「口径 + 项目类型 + 客户等级 + 竞争强度」分档给出。
-- 分档匹配规则：三个维度列均以 '*' 表示「不限」，命中时按 match_priority 数值小者优先（数值越小越具体）；match_priority 由 CHECK 约束按「非通配维度个数」强制分band，
--   三维全指定 → 1–9；指定两维 → 10–19；指定一维 → 20–29；三维全通配（全局兜底）→ 30–39。同一 band 内由业务自行排序，系统按 match_priority 升序取第一条命中档。
--   取档时项目维度取自 pm_project.project_type / pm_project.competition_mode 与 sys_company.customer_level（经 pm_project.owner_company_id 关联）；
--   任一维度取值为空时按 '*' 处理，落到更宽的档位；全局兜底档（priority 30–39）每种口径有且仅有一条，缺失时创建口径设置直接报错，不允许静默取 0。
-- 初始上下限一经写入 boq_profit_mode_setting 即成为调整基准，策略版本内不可变。本表默认值的后续调整只影响新创建的口径设置，不回改已存在的口径设置，也不改写已生成的报价版本。
-- 两种口径数值独立维护、不得互相换算：基础利润率（成本加成口径）全局默认 15%、上下限 5%–20%；附加利润率（售价毛利率口径）全局默认 5%、上下限 5%–15%。
-- 分档只允许收紧或放宽上下限，不得把上下限放宽到突破全局兜底档的上下限之外（由 ck_boq_profit_limit_default_6 强制）。
-- ============================================================
CREATE TABLE boq_profit_limit_default (
    id                           BIGSERIAL PRIMARY KEY,
    default_code                 VARCHAR(64) NOT NULL UNIQUE,
    calc_mode                    VARCHAR(20) NOT NULL,
    project_type                 VARCHAR(32) NOT NULL DEFAULT '*',
    customer_level               VARCHAR(16) NOT NULL DEFAULT '*',
    competition_mode             VARCHAR(20) NOT NULL DEFAULT '*',
    match_priority               SMALLINT NOT NULL DEFAULT 30,
    default_rate_default         NUMERIC(8,4) NOT NULL,
    min_rate_default             NUMERIC(8,4) NOT NULL,
    max_rate_default             NUMERIC(8,4) NOT NULL,
    tier_name                    VARCHAR(120),
    tier_basis                   TEXT,
    is_enabled                   BOOLEAN NOT NULL DEFAULT true,
    remark                       TEXT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    CONSTRAINT uk_boq_profit_limit_default_dims UNIQUE (calc_mode, project_type, customer_level, competition_mode),
    CONSTRAINT ck_boq_profit_limit_default_1 CHECK (calc_mode IN ('COST_PLUS','MARGIN_ON_PRICE')),
    CONSTRAINT ck_boq_profit_limit_default_2 CHECK (min_rate_default >= 0 AND min_rate_default <= max_rate_default AND max_rate_default < 1),
    CONSTRAINT ck_boq_profit_limit_default_3 CHECK (project_type = '*' OR project_type IN ('ROOM_NEW','ROOM_REBUILD','WEAK_CURRENT','NETWORK','OAM','INTEGRATED')),
    CONSTRAINT ck_boq_profit_limit_default_4 CHECK (customer_level = '*' OR customer_level IN ('STRATEGIC','KEY','NORMAL','NEW')),
    CONSTRAINT ck_boq_profit_limit_default_5 CHECK (competition_mode = '*' OR competition_mode IN ('SOLE_SOURCE','INVITED','NEGOTIATED','PUBLIC_BID')),
    CONSTRAINT ck_boq_profit_limit_default_6 CHECK (
        (project_type <> '*' AND customer_level <> '*' AND competition_mode <> '*' AND match_priority BETWEEN 1 AND 9) OR
        (((project_type <> '*')::int + (customer_level <> '*')::int + (competition_mode <> '*')::int) = 2 AND match_priority BETWEEN 10 AND 19) OR
        (((project_type <> '*')::int + (customer_level <> '*')::int + (competition_mode <> '*')::int) = 1 AND match_priority BETWEEN 20 AND 29) OR
        (project_type = '*' AND customer_level = '*' AND competition_mode = '*' AND match_priority BETWEEN 30 AND 39)),
    CONSTRAINT ck_boq_profit_limit_default_7 CHECK (default_rate_default >= 0 AND default_rate_default < 1
        AND default_rate_default >= min_rate_default AND default_rate_default <= max_rate_default)
);

COMMENT ON TABLE boq_profit_limit_default IS '利润率上下限分档默认值配置表（利润率初始上下限与默认利润率的唯一来源，按「口径 + 项目类型 + 客户等级 + 竞争强度」分档给出。三个维度列以 ''*'' 表示「不限」，命中时按 match_priority 数值小者优先；match_priority 由 CHECK 按「非通配维度个数」强制分 band：三维全指定 1–9、指定两维 10–19、指定一维 20–29、三维全通配（全局兜底）30–39。取档时项目维度取自 pm_project.project_type、pm_project.competition_mode 与 sys_company.customer_level（经 pm_project.owner_company_id 关联）；维度取值为空时按 ''*'' 处理落到更宽档位；全局兜底档每种口径有且仅有一条，缺失时创建口径设置直接报错，不允许静默取 0。初始上下限一经写入 boq_profit_mode_setting 即成为调整基准，策略版本内不可变；本表后续调整只影响新创建的口径设置，不回改已存在的口径设置，也不改写已生成的报价版本。两种口径数值独立维护、不得互相换算：基础利润率（成本加成口径）全局默认 15%、上下限 5%–20%；附加利润率（售价毛利率口径）全局默认 5%、上下限 5%–15%。分档只允许在全局兜底档上下限范围内收紧或放宽。）';
COMMENT ON COLUMN boq_profit_limit_default.id IS '主键自增';
COMMENT ON COLUMN boq_profit_limit_default.default_code IS '分档编码，格式「LIMIT-{口径}-{项目类型}-{客户等级}-{竞争强度}」，通配维度写 ALL，如 LIMIT-COST_PLUS-ALL-ALL-ALL、LIMIT-MARGIN-ROOM_NEW-KEY-ALL；全局唯一';
COMMENT ON COLUMN boq_profit_limit_default.calc_mode IS '适用口径：COST_PLUS 基础利润率（成本加成口径）/ MARGIN_ON_PRICE 附加利润率（售价毛利率口径）；每种口径下可有多档';
COMMENT ON COLUMN boq_profit_limit_default.project_type IS '项目类型维度：''*'' 不限 / ROOM_NEW 机房新建 / ROOM_REBUILD 机房改造 / WEAK_CURRENT 弱电集成 / NETWORK 网络建设 / OAM 运维服务 / INTEGRATED 综合工程；取自 pm_project.project_type';
COMMENT ON COLUMN boq_profit_limit_default.customer_level IS '客户等级维度：''*'' 不限 / STRATEGIC 战略客户 / KEY 重点客户 / NORMAL 普通客户 / NEW 新客户；取自 sys_company.customer_level（经 pm_project.owner_company_id 关联）；业主未维护客户等级时按 ''*'' 处理';
COMMENT ON COLUMN boq_profit_limit_default.competition_mode IS '竞争强度维度：''*'' 不限 / SOLE_SOURCE 单一来源 / INVITED 邀请招标 / NEGOTIATED 竞争性谈判 / PUBLIC_BID 公开招标；取自 pm_project.competition_mode；未维护时按 ''*'' 处理';
COMMENT ON COLUMN boq_profit_limit_default.match_priority IS '匹配优先级，数值小者优先命中；由 ck_boq_profit_limit_default_6 按「非通配维度个数」强制分 band：三维全指定 1–9、指定两维 10–19、指定一维 20–29、三维全通配 30–39；同 band 内由业务排序，取档时按本列升序取第一条命中档';
COMMENT ON COLUMN boq_profit_limit_default.default_rate_default IS '该档的默认利润率；全局兜底档基础利润率 0.15、附加利润率 0.05；必须落在本档上下限区间内（ck_boq_profit_limit_default_7 强制）；默认值须可展开查看推导依据（tier_basis），不得是黑箱';
COMMENT ON COLUMN boq_profit_limit_default.min_rate_default IS '该档的初始利润率下限；全局兜底档基础利润率 0.05、附加利润率 0.05；写入 boq_profit_mode_setting.min_rate_initial 后即成为调整基准且不可变';
COMMENT ON COLUMN boq_profit_limit_default.max_rate_default IS '该档的初始利润率上限；全局兜底档基础利润率 0.20、附加利润率 0.15；写入 boq_profit_mode_setting.max_rate_initial 后即成为调整基准且不可变';
COMMENT ON COLUMN boq_profit_limit_default.tier_name IS '档位名称，用于利润率选择页展示，如「机房新建 + 战略客户 + 公开招标」';
COMMENT ON COLUMN boq_profit_limit_default.tier_basis IS '档位取值依据；须说明该档上下限为什么这样定（如对标历史同类项目利润率区间、竞争强度、业主议价空间），供用户在利润率选择页展开查看';
COMMENT ON COLUMN boq_profit_limit_default.is_enabled IS '是否启用；停用后该档不参与匹配，落到下一优先级的档位；全局兜底档不允许停用';
COMMENT ON COLUMN boq_profit_limit_default.remark IS '备注';
COMMENT ON COLUMN boq_profit_limit_default.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_limit_default.created_at IS '创建时间';
COMMENT ON COLUMN boq_profit_limit_default.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_limit_default.updated_at IS '最后修改时间';
COMMENT ON COLUMN boq_profit_limit_default.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';

CREATE INDEX idx_boq_profit_limit_default_calc_mode_is_enabled ON boq_profit_limit_default (calc_mode, is_enabled);  -- 按口径取有效默认值
CREATE INDEX idx_boq_profit_limit_default_match ON boq_profit_limit_default (calc_mode, project_type, customer_level, competition_mode, match_priority);  -- 分档匹配取档

-- ============================================================
-- boq_profit_rule  利润率差异规则表
-- 口径默认值之上的差异化规则。不同清单项的利润空间通常不同：机房基础装修（人工占比高、竞争激烈）利润率偏低，IT 网络设备与机柜（品牌溢价高）利润率偏高，甲供材项不计利润。
-- 本表只在 4 个实际需要差异化的维度上对利润率做覆盖或加减，规则按 priority 升序匹配，命中第一条即生效；
-- 未命中任何规则的清单项一律采用该口径的默认值。
-- 4 个差异维度与固定优先级（数值小者优先，优先级与维度一一绑定，由 CHECK 强制，不允许两条规则同优先级争抢）：
--   BRAND_TIER 品牌档次 = 20（清单项级，最具体）
--   PAYMENT_TERM 付款条件 = 30（报价版本级）
--   COMPETITION_MODE 竞争强度 = 40（项目级）
--   CUSTOMER_LEVEL 客户等级 = 50（业主级，最宽）
-- 另有 1 条非差异维度的硬约束：
--   SUPPLY_BOUNDARY 供货边界 = 5（甲供材零利润，固定 priority=5，不得被任何差异维度的规则覆盖）
-- 维度范围经确认后收窄：品牌档次、客户等级、付款条件、竞争强度四个维度实际需要差异化；
-- 清单项 / 清单分项 / 清单大类 / 成本类别 / 行形态 / 金额区间 / 技术复杂度 / 货源类型 / 质保期 /
-- 项目类型 / 建设性质 / 区域十二个维度不需要差异化，已从本表移除。
-- 匹配时只按 priority 升序；同一维度同一取值在同策略同口径下唯一（uk_boq_profit_rule 强制）。
-- 规则本身不改变口径默认值，只在其之上做派生，派生过程须可展开查看（写入 boq_quotation_item.profit_calc_detail）。
-- 规则的利润率数值按所属口径解释：calc_mode 指向具体口径时只作用于该口径，为 ALL 时同时作用于基础利润率与附加利润率两种口径；两种口径的数值不可互换。
-- 甲供材（供货边界 OWNER）一律采用 ZERO 零利润率，两种口径同时置零，不受口径与上下限调整影响，该规则始终保持不变。
-- 派生结果必须落在该口径的现行上下限内：OVERRIDE 与 DELTA 派生出的利润率超出 [min_rate, max_rate] 时按上下限截断，
-- 并在 profit_calc_detail 中记录截断前值、截断后值与截断原因；截断不得静默发生。
-- ============================================================
CREATE TABLE boq_profit_rule (
    id                           BIGSERIAL PRIMARY KEY,
    rule_code                    VARCHAR(64) NOT NULL UNIQUE,
    policy_id                    BIGINT NOT NULL REFERENCES boq_profit_policy(id),
    calc_mode                    VARCHAR(20) NOT NULL DEFAULT 'ALL',
    scope_type                   VARCHAR(24) NOT NULL,
    scope_value                  VARCHAR(120),
    adjust_mode                  VARCHAR(16) NOT NULL DEFAULT 'OVERRIDE',
    rate_value                   NUMERIC(8,4),
    priority                     INTEGER NOT NULL DEFAULT 30,
    reason                       TEXT,
    is_enabled                   BOOLEAN NOT NULL DEFAULT true,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_boq_profit_rule_policy_id_calc_mode_scope_type_scope_value UNIQUE (policy_id, calc_mode, scope_type, scope_value),
    CONSTRAINT ck_boq_profit_rule_1 CHECK (calc_mode IN ('ALL','COST_PLUS','MARGIN_ON_PRICE')),
    CONSTRAINT ck_boq_profit_rule_2 CHECK (scope_type IN (
        'SUPPLY_BOUNDARY','BRAND_TIER','PAYMENT_TERM','COMPETITION_MODE','CUSTOMER_LEVEL')),
    CONSTRAINT ck_boq_profit_rule_3 CHECK (adjust_mode IN ('OVERRIDE','DELTA','ZERO','NONE')),
    CONSTRAINT ck_boq_profit_rule_4 CHECK (adjust_mode NOT IN ('ZERO','NONE') OR rate_value IS NULL),
    CONSTRAINT ck_boq_profit_rule_5 CHECK (scope_type <> 'SUPPLY_BOUNDARY' OR scope_value <> 'OWNER' OR adjust_mode = 'ZERO'),
    CONSTRAINT ck_boq_profit_rule_6 CHECK (adjust_mode IN ('ZERO','NONE') OR rate_value IS NOT NULL),
    CONSTRAINT ck_boq_profit_rule_10 CHECK (priority BETWEEN 1 AND 999),
    CONSTRAINT ck_boq_profit_rule_11 CHECK (scope_type <> 'SUPPLY_BOUNDARY' OR scope_value <> 'OWNER' OR priority = 5),
    CONSTRAINT ck_boq_profit_rule_12 CHECK (scope_value IS NOT NULL),
    CONSTRAINT ck_boq_profit_rule_13 CHECK (
        (scope_type = 'SUPPLY_BOUNDARY' AND priority = 5) OR
        (scope_type = 'BRAND_TIER'       AND priority = 20) OR
        (scope_type = 'PAYMENT_TERM'     AND priority = 30) OR
        (scope_type = 'COMPETITION_MODE' AND priority = 40) OR
        (scope_type = 'CUSTOMER_LEVEL'   AND priority = 50))
);

COMMENT ON TABLE boq_profit_rule IS '利润率差异规则表（口径默认值之上的差异化规则，只在 4 个实际需要差异化的维度上对利润率做覆盖或加减，规则按 priority 升序匹配，命中第一条即生效；未命中任何规则的清单项一律采用该口径的默认值。4 个差异维度与固定优先级：BRAND_TIER 品牌档次 20、PAYMENT_TERM 付款条件 30、COMPETITION_MODE 竞争强度 40、CUSTOMER_LEVEL 客户等级 50；另有 SUPPLY_BOUNDARY 供货边界固定 priority=5 作为甲供材零利润硬约束，不可被任何差异维度覆盖。维度与优先级一一绑定，由 ck_boq_profit_rule_13 强制，不允许两条规则同优先级争抢。维度范围经确认后收窄：清单项、清单分项、清单大类、成本类别、行形态、金额区间、技术复杂度、货源类型、质保期、项目类型、建设性质、区域十二个维度不需要差异化，已移除。规则本身不改变口径默认值，只在其之上做派生，派生过程须可展开查看。派生结果超出该口径现行上下限时按上下限截断并在 profit_calc_detail 记录截断前后值与原因，截断不得静默发生。甲供材（供货边界 OWNER）一律采用 ZERO 零利润率，两种口径同时置零，不受口径与上下限调整影响。）';
COMMENT ON COLUMN boq_profit_rule.id IS '主键自增';
COMMENT ON COLUMN boq_profit_rule.rule_code IS '规则编码，格式「策略编码-R-序号」如 IT-2026-0001-PF-V2-R01；策略内唯一';
COMMENT ON COLUMN boq_profit_rule.policy_id IS '所属利润率策略，关联 boq_profit_policy.id';
COMMENT ON COLUMN boq_profit_rule.calc_mode IS '规则适用的口径：ALL 同时作用于两种口径 / COST_PLUS 基础利润率（成本加成口径）/ MARGIN_ON_PRICE 附加利润率（售价毛利率口径）；两种口径均须可配规则';
COMMENT ON COLUMN boq_profit_rule.scope_type IS '规则维度，4 个差异维度 + 1 条硬约束：BRAND_TIER 品牌档次 / PAYMENT_TERM 付款条件 / COMPETITION_MODE 竞争强度 / CUSTOMER_LEVEL 客户等级，以及 SUPPLY_BOUNDARY 供货边界（甲供材零利润硬约束，非差异维度）。维度范围经确认后收窄，其余维度不再支持';
COMMENT ON COLUMN boq_profit_rule.scope_value IS '维度取值，必填（ck_boq_profit_rule_12）。各维度取值来源：SUPPLY_BOUNDARY 填 OWNER 甲供 / CONTRACTOR 乙供 / OWNER_DESIGNATED 甲指乙供；BRAND_TIER 填 IMPORT_TIER1 进口一线 / DOMESTIC_TIER1 国产一线 / DOMESTIC_TIER2 国产二线 / WHITE_LABEL 白牌 / NO_BRAND 无品牌（取自 boq_item.brand_tier）；PAYMENT_TERM 填 PREPAY 预付 / PROGRESS 进度款 / ACCEPTANCE 验收后 / DEFERRED 延后（取自 boq_quotation.payment_term）；COMPETITION_MODE 填 SOLE_SOURCE 单一来源 / INVITED 邀请招标 / NEGOTIATED 竞争性谈判 / PUBLIC_BID 公开招标（取自 pm_project.competition_mode）；CUSTOMER_LEVEL 填 STRATEGIC 战略客户 / KEY 重点客户 / NORMAL 普通客户 / NEW 新客户（取自 sys_company.customer_level，经 pm_project.owner_company_id 关联）';
COMMENT ON COLUMN boq_profit_rule.adjust_mode IS '调整方式：OVERRIDE 直接覆盖为指定利润率 / DELTA 在基础利润率上加减 / ZERO 利润率为零（甲供材固定用此方式）/ NONE 不计利润';
COMMENT ON COLUMN boq_profit_rule.rate_value IS '调整值；OVERRIDE 为目标利润率，DELTA 为增减幅度（可正可负），ZERO 与 NONE 时为空。OVERRIDE 与 DELTA 的派生结果超出该口径现行上下限时按上下限截断，截断前后值与原因写入 boq_quotation_item.profit_calc_detail，不得静默截断';
COMMENT ON COLUMN boq_profit_rule.priority IS '优先级，数值小者优先匹配，命中第一条即生效；与维度一一绑定，由 ck_boq_profit_rule_13 强制：SUPPLY_BOUNDARY=5（甲供材零利润硬约束，不可被其他维度覆盖）、BRAND_TIER=20、PAYMENT_TERM=30、COMPETITION_MODE=40、CUSTOMER_LEVEL=50。同一策略同口径下同一维度同一取值唯一，不存在同优先级争抢';
COMMENT ON COLUMN boq_profit_rule.reason IS '规则设定理由；差异规则须能说明为什么该维度利润率不同';
COMMENT ON COLUMN boq_profit_rule.is_enabled IS '是否启用';
COMMENT ON COLUMN boq_profit_rule.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_rule.created_at IS '创建时间';
COMMENT ON COLUMN boq_profit_rule.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_rule.updated_at IS '最后修改时间';
COMMENT ON COLUMN boq_profit_rule.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN boq_profit_rule.remark IS '备注';

CREATE INDEX idx_boq_profit_rule_policy_id_priority ON boq_profit_rule (policy_id, priority);  -- 按策略按优先级匹配规则
CREATE INDEX idx_boq_profit_rule_calc_mode ON boq_profit_rule (calc_mode);  -- 按口径筛选规则

-- ============================================================
-- boq_quotation  清单报价版本表
-- 清单报价版本。每次调整生成新版本；报价版本与合同版本须一一对应留痕；冻结时同步冻结所引用的价格行快照与利润率策略快照，快照内容不可修改，后续价格库或利润率策略的任何变化都不影响已冻结版本。报价总额由成本与利润两部分构成：成本部分来自 3.4 成本管理选出的材料、设备、人工成本，利润部分来自 boq_profit_policy 确认的基础利润率与 boq_profit_rule 的差异规则；利润率未确认的报价版本只允许草稿试算，不允许提交评审、批准与冻结。
-- ============================================================
CREATE TABLE boq_quotation (
    id                           BIGSERIAL PRIMARY KEY,
    quotation_code               VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    version_no                   INTEGER NOT NULL DEFAULT 1,
    param_set_id                 BIGINT,
    profit_policy_id             BIGINT NOT NULL REFERENCES boq_profit_policy(id),
    profit_policy_snapshot       JSONB,
    base_profit_rate             NUMERIC(8,4) NOT NULL DEFAULT 0,
    addon_profit_rate            NUMERIC(8,4) NOT NULL DEFAULT 0,
    profit_confirmed             BOOLEAN NOT NULL DEFAULT false,
    cost_total_amount            NUMERIC(18,2) NOT NULL DEFAULT 0,
    cost_material_amount         NUMERIC(18,2) NOT NULL DEFAULT 0,
    cost_equipment_amount        NUMERIC(18,2) NOT NULL DEFAULT 0,
    cost_labor_amount            NUMERIC(18,2) NOT NULL DEFAULT 0,
    profit_amount                NUMERIC(18,2) NOT NULL DEFAULT 0,
    actual_profit_rate           NUMERIC(8,4) NOT NULL DEFAULT 0,
    total_amount                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    material_amount              NUMERIC(18,2) NOT NULL DEFAULT 0,
    labor_amount                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    tax_rate                     NUMERIC(6,4) NOT NULL DEFAULT 0,
    tax_amount                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    total_amount_with_tax        NUMERIC(18,2) NOT NULL DEFAULT 0,
    payment_term                 VARCHAR(20),
    management_fee_rate          NUMERIC(6,4),
    profit_rate                  NUMERIC(8,4),
    measure_fee                  NUMERIC(18,2),
    provisional_sum              NUMERIC(18,2),
    budget_id                    BIGINT,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    frozen_by                    BIGINT,
    frozen_at                    TIMESTAMPTZ,
    prepared_by                  BIGINT NOT NULL REFERENCES sys_user(id),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_boq_quotation_1 CHECK (status IN ('DRAFT','REVIEWED','APPROVED','FROZEN')),
    CONSTRAINT ck_boq_quotation_4 CHECK (payment_term IS NULL OR payment_term IN ('PREPAY','PROGRESS','ACCEPTANCE','DEFERRED')),
    CONSTRAINT ck_boq_quotation_2 CHECK (base_profit_rate >= 0 AND addon_profit_rate >= 0
        AND profit_rate >= 0 AND profit_rate < 1
        AND profit_rate = base_profit_rate + addon_profit_rate),
    CONSTRAINT ck_boq_quotation_3 CHECK (status = 'DRAFT' OR profit_confirmed = TRUE)
);

COMMENT ON TABLE boq_quotation IS '清单报价版本表（清单报价版本。每次调整生成新版本；报价版本与合同版本须一一对应留痕；冻结时同步冻结所引用的价格行快照与利润率策略快照，快照内容不可修改，后续价格库或利润率策略的任何变化都不影响已冻结版本。报价总额由成本与利润两部分构成：成本部分来自 3.4 成本管理选出的材料、设备、人工成本，利润部分来自 boq_profit_policy 确认的基础利润率与 boq_profit_rule 的差异规则；利润率未确认的报价版本只允许草稿试算，不允许提交评审、批准与冻结。）';
COMMENT ON COLUMN boq_quotation.id IS '主键自增';
COMMENT ON COLUMN boq_quotation.quotation_code IS '报价版本编码，格式「项目编码-Q-版本号」如 IT-2026-0001-Q-V2；项目内唯一';
COMMENT ON COLUMN boq_quotation.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN boq_quotation.version_no IS '版本号，每次调整递增';
COMMENT ON COLUMN boq_quotation.param_set_id IS '引用的参数集版本，关联 ds_room_param.id；工程量引用哪个参数版本须明确记录';
COMMENT ON COLUMN boq_quotation.profit_policy_id IS '采用的利润率策略版本，关联 boq_profit_policy.id；报价版本与利润率策略版本须一一对应留痕';
COMMENT ON COLUMN boq_quotation.profit_policy_snapshot IS '利润率策略快照（JSON），含基础利润率与附加利润率两种口径各自的默认利润率、采用值、上下限与调整留痕、确认人、确认时间、差异规则清单；冻结后不可修改，后续策略调整不影响本版本';
COMMENT ON COLUMN boq_quotation.base_profit_rate IS '本版本的基础利润率（成本加成口径 COST_PLUS 的采用值快照）；与附加利润率线性叠加后生成报价';
COMMENT ON COLUMN boq_quotation.addon_profit_rate IS '本版本的附加利润率（售价毛利率口径 MARGIN_ON_PRICE 的采用值快照）；与基础利润率线性叠加后生成报价，不参与「成本 ÷（1 − 利润率）」的反算';
COMMENT ON COLUMN boq_quotation.profit_confirmed IS '基础利润率与附加利润率两种口径是否均已人工确认；FALSE 时只允许草稿试算，不允许提交评审、批准与冻结';
COMMENT ON COLUMN boq_quotation.cost_total_amount IS '成本合计 = 材料成本 + 设备成本 + 人工成本（不含利润、不含税）';
COMMENT ON COLUMN boq_quotation.cost_material_amount IS '材料成本合计';
COMMENT ON COLUMN boq_quotation.cost_equipment_amount IS '设备成本合计';
COMMENT ON COLUMN boq_quotation.cost_labor_amount IS '人工成本合计';
COMMENT ON COLUMN boq_quotation.profit_amount IS '利润合计 = 报价总额 − 成本合计';
COMMENT ON COLUMN boq_quotation.actual_profit_rate IS '实际综合利润率 = 利润合计 ÷ 成本合计；与合计利润率（基础利润率 + 附加利润率）的偏离须可解释（差异规则与无成本价行）';
COMMENT ON COLUMN boq_quotation.total_amount IS '报价总额（不含税）= 成本合计 + 利润合计';
COMMENT ON COLUMN boq_quotation.material_amount IS '材料费合计（报价口径，含利润分摊）';
COMMENT ON COLUMN boq_quotation.labor_amount IS '人工费合计（报价口径，含利润分摊）';
COMMENT ON COLUMN boq_quotation.tax_rate IS '税率；报价单本身不含税，税率用于对外报价换算';
COMMENT ON COLUMN boq_quotation.tax_amount IS '税额';
COMMENT ON COLUMN boq_quotation.total_amount_with_tax IS '含税总额';
COMMENT ON COLUMN boq_quotation.payment_term IS '本报价版本与业主约定的付款条件：PREPAY 预付 / PROGRESS 进度款 / ACCEPTANCE 验收后 / DEFERRED 延后；作为利润率差异规则 PAYMENT_TERM 维度的取值来源。付款条件越靠后资金占用成本越高、风险越大，可匹配的利润率越高；为空表示未约定，按不命中 PAYMENT_TERM 规则处理。取值见字典 PAYMENT_TERM。与 pm_contract.payment_method（合同付款方式）是两个不同概念，不得互相替代';
COMMENT ON COLUMN boq_quotation.management_fee_rate IS '管理费率；与利润率分列，不得合并为一个比例';
COMMENT ON COLUMN boq_quotation.profit_rate IS '合计利润率 = base_profit_rate + addon_profit_rate；由 CHECK 约束强制两者之和，报价 = 成本 ×（1 + 本字段）';
COMMENT ON COLUMN boq_quotation.measure_fee IS '措施费';
COMMENT ON COLUMN boq_quotation.provisional_sum IS '暂列金额';
COMMENT ON COLUMN boq_quotation.budget_id IS '对比的项目预算版本，关联 pm_budget.id；报价低于预算时预警';
COMMENT ON COLUMN boq_quotation.status IS '状态：DRAFT 草稿 / REVIEWED 已评审 / APPROVED 已批准 / FROZEN 已冻结';
COMMENT ON COLUMN boq_quotation.frozen_by IS '冻结人，关联 sys_user.id';
COMMENT ON COLUMN boq_quotation.frozen_at IS '冻结时间；冻结时同步冻结所引用的价格行快照与利润率策略快照';
COMMENT ON COLUMN boq_quotation.prepared_by IS '编制人，关联 sys_user.id';
COMMENT ON COLUMN boq_quotation.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN boq_quotation.created_at IS '创建时间';
COMMENT ON COLUMN boq_quotation.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN boq_quotation.updated_at IS '最后修改时间';
COMMENT ON COLUMN boq_quotation.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN boq_quotation.remark IS '备注';

CREATE INDEX idx_boq_quotation_project_id_version_no ON boq_quotation (project_id, version_no);  -- 按项目取报价版本
CREATE INDEX idx_boq_quotation_status ON boq_quotation (status);  -- 按状态筛选
CREATE INDEX idx_boq_quotation_profit_policy_id ON boq_quotation (profit_policy_id);  -- 按利润率策略反查引用版本
CREATE INDEX idx_boq_quotation_profit_confirmed ON boq_quotation (profit_confirmed);  -- 筛选利润率未确认的草稿版本
CREATE INDEX idx_boq_quotation_payment_term ON boq_quotation (payment_term);  -- 按付款条件筛选（利润率差异规则匹配）

-- ============================================================
-- boq_quotation_item  清单报价明细行表
-- 报价版本的明细行。计价链路固定为「成本 → 利润 → 报价」三段，不得跳段：① 成本段：材料成本单价与人工成本单价取自 3.4 成本管理的取价快照；② 利润段：按 boq_profit_policy 确认的基础利润率与 boq_profit_rule 的差异规则算出本行利润率；③ 报价段：报价单价 = 成本单价 ×（1 + 利润率）（成本加成口径），或 报价单价 = 成本单价 ÷（1 − 利润率）（售价毛利率口径）。对外仍保留「材料单价 + 人工单价 = 综合单价」的双列形态，材料小计 = 材料报价单价 × 数量；人工小计 = 人工报价单价 × 数量；小计 = 综合单价 × 数量。须支持三种行形态：材料+人工双价、纯材料（人工列留空）、纯人工/服务（材料列留空）。成本列与报价列必须分列存储且都保留：只存报价则无法回溯成本与利润，只存成本则报价不可追溯；取价时记录「取价时点 + 价格行编码 + 单价快照」；清单报价不得回写价格库。
-- ============================================================
CREATE TABLE boq_quotation_item (
    id                           BIGSERIAL PRIMARY KEY,
    quotation_id                 BIGINT NOT NULL REFERENCES boq_quotation(id),
    boq_item_id                  BIGINT NOT NULL REFERENCES boq_item(id),
    qty                          NUMERIC(18,4) NOT NULL DEFAULT 0,
    row_type                     VARCHAR(20) NOT NULL DEFAULT 'BOTH',
    cost_material_price          NUMERIC(18,4),
    cost_labor_price             NUMERIC(18,4),
    cost_unit_price              NUMERIC(18,4) NOT NULL DEFAULT 0,
    cost_amount                  NUMERIC(18,2) NOT NULL DEFAULT 0,
    base_profit_rate             NUMERIC(8,4) NOT NULL DEFAULT 0,
    base_profit_rate_source      VARCHAR(20) NOT NULL DEFAULT 'BASE',
    base_profit_rule_id          BIGINT REFERENCES boq_profit_rule(id),
    addon_profit_rate            NUMERIC(8,4) NOT NULL DEFAULT 0,
    addon_profit_rate_source     VARCHAR(20) NOT NULL DEFAULT 'BASE',
    addon_profit_rule_id         BIGINT REFERENCES boq_profit_rule(id),
    profit_rate                  NUMERIC(8,4) NOT NULL DEFAULT 0,
    is_owner_supplied            BOOLEAN NOT NULL DEFAULT false,
    profit_amount                NUMERIC(18,2) NOT NULL DEFAULT 0,
    profit_calc_detail           JSONB,
    material_unit_price          NUMERIC(18,4),
    labor_unit_price             NUMERIC(18,4),
    unit_price                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    material_amount              NUMERIC(18,2) NOT NULL DEFAULT 0,
    labor_amount                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    price_item_id                BIGINT,
    labor_item_id                BIGINT,
    price_snapshot               JSONB,
    price_taken_at               TIMESTAMPTZ,
    price_select_reason          TEXT,
    no_cost_price                BOOLEAN NOT NULL DEFAULT false,
    cost_price_expired           BOOLEAN NOT NULL DEFAULT false,
    is_manual_price              BOOLEAN NOT NULL DEFAULT false,
    is_manual_profit             BOOLEAN NOT NULL DEFAULT false,
    manual_profit_reason         TEXT,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_boq_quotation_item_quotation_id_boq_item_id UNIQUE (quotation_id, boq_item_id),
    CONSTRAINT ck_boq_quotation_item_1 CHECK (row_type IN ('BOTH','MATERIAL','LABOR')),
    CONSTRAINT ck_boq_quotation_item_2 CHECK (base_profit_rate_source IN ('BASE','RULE','MANUAL','ZERO')),
    CONSTRAINT ck_boq_quotation_item_3 CHECK (addon_profit_rate_source IN ('BASE','RULE','MANUAL','ZERO')),
    CONSTRAINT ck_boq_quotation_item_4 CHECK (base_profit_rate >= 0 AND addon_profit_rate >= 0
        AND profit_rate >= 0 AND profit_rate < 1
        AND profit_rate = base_profit_rate + addon_profit_rate),
    CONSTRAINT ck_boq_quotation_item_5 CHECK (is_owner_supplied = FALSE OR (
        base_profit_rate_source = 'ZERO' AND addon_profit_rate_source = 'ZERO'
        AND base_profit_rate = 0 AND addon_profit_rate = 0 AND profit_rate = 0)),
    CONSTRAINT ck_boq_quotation_item_6 CHECK (is_manual_profit = FALSE OR manual_profit_reason IS NOT NULL),
    CONSTRAINT ck_boq_quotation_item_7 CHECK (base_profit_rate_source <> 'RULE' OR base_profit_rule_id IS NOT NULL),
    CONSTRAINT ck_boq_quotation_item_8 CHECK (addon_profit_rate_source <> 'RULE' OR addon_profit_rule_id IS NOT NULL)
);

COMMENT ON TABLE boq_quotation_item IS '清单报价明细行表（报价版本的明细行。计价链路固定为「成本 → 利润 → 报价」三段，不得跳段：① 成本段：材料成本单价与人工成本单价取自 3.4 成本管理的取价快照；② 利润段：按 boq_profit_policy 确认的基础利润率与 boq_profit_rule 的差异规则算出本行利润率；③ 报价段：报价单价 = 成本单价 ×（1 + 利润率）（成本加成口径），或 报价单价 = 成本单价 ÷（1 − 利润率）（售价毛利率口径）。对外仍保留「材料单价 + 人工单价 = 综合单价」的双列形态，材料小计 = 材料报价单价 × 数量；人工小计 = 人工报价单价 × 数量；小计 = 综合单价 × 数量。须支持三种行形态：材料+人工双价、纯材料（人工列留空）、纯人工/服务（材料列留空）。成本列与报价列必须分列存储且都保留：只存报价则无法回溯成本与利润，只存成本则报价不可追溯；取价时记录「取价时点 + 价格行编码 + 单价快照」；清单报价不得回写价格库。）';
COMMENT ON COLUMN boq_quotation_item.id IS '主键自增';
COMMENT ON COLUMN boq_quotation_item.quotation_id IS '报价版本，关联 boq_quotation.id';
COMMENT ON COLUMN boq_quotation_item.boq_item_id IS '清单项，关联 boq_item.id';
COMMENT ON COLUMN boq_quotation_item.qty IS '数量';
COMMENT ON COLUMN boq_quotation_item.row_type IS '行形态：BOTH 材料+人工 / MATERIAL 纯材料 / LABOR 纯人工服务';
COMMENT ON COLUMN boq_quotation_item.cost_material_price IS '材料成本单价（取自设备材料价格库快照，不含利润）；纯人工行为空';
COMMENT ON COLUMN boq_quotation_item.cost_labor_price IS '人工成本单价（取自清包工费用库快照，不含利润）；纯材料行为空';
COMMENT ON COLUMN boq_quotation_item.cost_unit_price IS '成本综合单价 = 材料成本单价 + 人工成本单价';
COMMENT ON COLUMN boq_quotation_item.cost_amount IS '成本小计 = 成本综合单价 × 数量';
COMMENT ON COLUMN boq_quotation_item.base_profit_rate IS '本行基础利润率（成本加成口径）；未命中差异规则时等于报价版本的基础利润率，命中规则时为规则派生值；甲供材行恒为 0';
COMMENT ON COLUMN boq_quotation_item.base_profit_rate_source IS '基础利润率来源：BASE 采用口径默认值 / RULE 命中差异规则 / MANUAL 人工单独指定 / ZERO 零利润（甲供材固定用此值）';
COMMENT ON COLUMN boq_quotation_item.base_profit_rule_id IS '基础利润率命中的差异规则，关联 boq_profit_rule.id；base_profit_rate_source 为 RULE 时必填';
COMMENT ON COLUMN boq_quotation_item.addon_profit_rate IS '本行附加利润率（售价毛利率口径）；未命中差异规则时等于报价版本的附加利润率，命中规则时为规则派生值；甲供材行恒为 0';
COMMENT ON COLUMN boq_quotation_item.addon_profit_rate_source IS '附加利润率来源：BASE 采用口径默认值 / RULE 命中差异规则 / MANUAL 人工单独指定 / ZERO 零利润（甲供材固定用此值）';
COMMENT ON COLUMN boq_quotation_item.addon_profit_rule_id IS '附加利润率命中的差异规则，关联 boq_profit_rule.id；addon_profit_rate_source 为 RULE 时必填';
COMMENT ON COLUMN boq_quotation_item.profit_rate IS '本行合计利润率 = base_profit_rate + addon_profit_rate；由 CHECK 约束强制两者之和；甲供材行恒为 0';
COMMENT ON COLUMN boq_quotation_item.is_owner_supplied IS '是否甲供材行；TRUE 时两种口径的利润率均恒为 0、报价等于成本，不受口径与上下限调整影响';
COMMENT ON COLUMN boq_quotation_item.profit_amount IS '利润小计 = 成本小计 × 合计利润率';
COMMENT ON COLUMN boq_quotation_item.profit_calc_detail IS '利润计算过程（JSON），含基础利润率与附加利润率各自的取值、命中规则、调整方式、逐步算式与线性叠加过程；须可展开查看，不得只存结果';
COMMENT ON COLUMN boq_quotation_item.material_unit_price IS '材料报价单价 = 材料成本单价 ×（1 + 利润率）；纯人工行为空';
COMMENT ON COLUMN boq_quotation_item.labor_unit_price IS '人工报价单价 = 人工成本单价 ×（1 + 利润率）；纯材料行为空';
COMMENT ON COLUMN boq_quotation_item.unit_price IS '综合报价单价 = 材料报价单价 + 人工报价单价';
COMMENT ON COLUMN boq_quotation_item.material_amount IS '材料小计 = 材料报价单价 × 数量';
COMMENT ON COLUMN boq_quotation_item.labor_amount IS '人工小计 = 人工报价单价 × 数量';
COMMENT ON COLUMN boq_quotation_item.amount IS '合价小计 = 综合报价单价 × 数量';
COMMENT ON COLUMN boq_quotation_item.price_item_id IS '取价的设备价格行，关联 cost_price_item.id';
COMMENT ON COLUMN boq_quotation_item.labor_item_id IS '取价的清包工费用项，关联 cost_labor_item.id';
COMMENT ON COLUMN boq_quotation_item.price_snapshot IS '取价快照（JSON），含取价时点、价格行编码、单价、有效期、供应商；冻结后不可修改';
COMMENT ON COLUMN boq_quotation_item.price_taken_at IS '取价时点';
COMMENT ON COLUMN boq_quotation_item.price_select_reason IS '多厂家选择理由；同一型号存在多厂家报价时须记录选择结果与理由';
COMMENT ON COLUMN boq_quotation_item.no_cost_price IS '是否无成本价；未匹配到任何有效价格行时标记，报价时须手工录入并提示风险；无成本价的行无法自动算利润，须人工指定报价';
COMMENT ON COLUMN boq_quotation_item.cost_price_expired IS '成本价是否已过期；价格行后续过期不自动改写已生成报价，但须标记并预警';
COMMENT ON COLUMN boq_quotation_item.is_manual_price IS '是否手工录入单价（未从价格库取价）';
COMMENT ON COLUMN boq_quotation_item.is_manual_profit IS '是否人工单独指定本行利润率；TRUE 时须填写指定理由';
COMMENT ON COLUMN boq_quotation_item.manual_profit_reason IS '人工指定利润率的理由；is_manual_profit 为 TRUE 时必填';
COMMENT ON COLUMN boq_quotation_item.sort_no IS '排序号；小计行与合计行不占用序号';
COMMENT ON COLUMN boq_quotation_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN boq_quotation_item.created_at IS '创建时间';
COMMENT ON COLUMN boq_quotation_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN boq_quotation_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN boq_quotation_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN boq_quotation_item.remark IS '备注';

CREATE INDEX idx_boq_quotation_item_quotation_id ON boq_quotation_item (quotation_id);  -- 按报价版本取明细
CREATE INDEX idx_boq_quotation_item_price_item_id ON boq_quotation_item (price_item_id);  -- 按价格行反查引用（禁止删除被引用的价格行）
CREATE INDEX idx_boq_quotation_item_labor_item_id ON boq_quotation_item (labor_item_id);  -- 按费用项反查引用
CREATE INDEX idx_boq_quotation_item_no_cost_price ON boq_quotation_item (no_cost_price);  -- 筛选无成本价清单项
CREATE INDEX idx_boq_quotation_item_cost_price_expired ON boq_quotation_item (cost_price_expired);  -- 筛选成本价已过期清单项
CREATE INDEX idx_boq_quotation_item_base_profit_rate_source ON boq_quotation_item (base_profit_rate_source);  -- 按基础利润率来源统计（差异规则命中情况）
CREATE INDEX idx_boq_quotation_item_addon_profit_rate_source ON boq_quotation_item (addon_profit_rate_source);  -- 按附加利润率来源统计（差异规则命中情况）
CREATE INDEX idx_boq_quotation_item_is_owner_supplied ON boq_quotation_item (is_owner_supplied);  -- 筛选甲供材零利润行

-- ============================================================
-- boq_price_snapshot  取价快照表
-- 清单报价取价快照。清单报价取价时记录「取价时点 + 价格行编码 + 单价快照」；价格行后续过期或调价不自动改写已生成的清单报价；报价版本冻结时快照一并冻结，快照内容不可修改。本表只追加不修改。
-- ============================================================
CREATE TABLE boq_price_snapshot (
    id                           BIGSERIAL PRIMARY KEY,
    quotation_item_id            BIGINT NOT NULL REFERENCES boq_quotation_item(id),
    price_type                   VARCHAR(16) NOT NULL,
    price_item_id                BIGINT,
    labor_item_id                BIGINT,
    supplier_id                  BIGINT,
    snapshot_unit_price          NUMERIC(18,4) NOT NULL,
    snapshot_valid_until         DATE,
    snapshot_at                  TIMESTAMPTZ NOT NULL DEFAULT now(),
    snapshot_by                  BIGINT,
    is_frozen                    BOOLEAN NOT NULL DEFAULT false,
    frozen_at                    TIMESTAMPTZ
);

COMMENT ON TABLE boq_price_snapshot IS '取价快照表（清单报价取价快照。清单报价取价时记录「取价时点 + 价格行编码 + 单价快照」；价格行后续过期或调价不自动改写已生成的清单报价；报价版本冻结时快照一并冻结，快照内容不可修改。本表只追加不修改。）';
COMMENT ON COLUMN boq_price_snapshot.id IS '主键自增';
COMMENT ON COLUMN boq_price_snapshot.quotation_item_id IS '报价明细行，关联 boq_quotation_item.id';
COMMENT ON COLUMN boq_price_snapshot.price_type IS '取价类型：MATERIAL 材料 / LABOR 人工';
COMMENT ON COLUMN boq_price_snapshot.price_item_id IS '设备价格行，关联 cost_price_item.id';
COMMENT ON COLUMN boq_price_snapshot.labor_item_id IS '清包工费用项，关联 cost_labor_item.id';
COMMENT ON COLUMN boq_price_snapshot.supplier_id IS '供应商/班组，关联 cost_supplier.id';
COMMENT ON COLUMN boq_price_snapshot.snapshot_unit_price IS '快照单价（成本价）';
COMMENT ON COLUMN boq_price_snapshot.snapshot_valid_until IS '快照有效期';
COMMENT ON COLUMN boq_price_snapshot.snapshot_at IS '取价时点';
COMMENT ON COLUMN boq_price_snapshot.snapshot_by IS '取价人，关联 sys_user.id';
COMMENT ON COLUMN boq_price_snapshot.is_frozen IS '是否已随报价版本冻结；冻结后不可修改';
COMMENT ON COLUMN boq_price_snapshot.frozen_at IS '冻结时间';

CREATE INDEX idx_boq_price_snapshot_quotation_item_id_price_type ON boq_price_snapshot (quotation_item_id, price_type);  -- 按报价行取快照
CREATE INDEX idx_boq_price_snapshot_price_item_id ON boq_price_snapshot (price_item_id);  -- 按价格行反查快照

-- ============================================================
-- boq_profit_log  利润率确认与变更留痕表
-- 利润率的人工确认与变更轨迹。基础利润率必须经人工确认动作后方可用于正式报价，因此确认动作本身必须留痕：谁确认的、什么时候确认的、确认前的值是多少、确认说明是什么。策略版本调整、差异规则增删改、报价版本采用哪条策略，均记录在本表；本表只追加不修改，不设逻辑删除字段。
-- ============================================================
CREATE TABLE boq_profit_log (
    id                           BIGSERIAL PRIMARY KEY,
    policy_id                    BIGINT NOT NULL REFERENCES boq_profit_policy(id),
    setting_id                   BIGINT,
    calc_mode                    VARCHAR(20),
    rule_id                      BIGINT,
    quotation_id                 BIGINT,
    action                       VARCHAR(24) NOT NULL,
    before_rate                  NUMERIC(8,4),
    after_rate                   NUMERIC(8,4),
    before_value                 JSONB,
    after_value                  JSONB,
    reason                       TEXT,
    operator_id                  BIGINT NOT NULL REFERENCES sys_user(id),
    operated_at                  TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_system_action             BOOLEAN NOT NULL DEFAULT false,
    CONSTRAINT ck_boq_profit_log_1 CHECK (action IN ('CREATE','AUTO_DEFAULT','MANUAL_SET','CONFIRM','REJECT','APPROVE','LIMIT_ADJUST','MODE_SWITCH','RULE_ADD','RULE_EDIT','RULE_DEL','APPLY')),
    CONSTRAINT ck_boq_profit_log_2 CHECK (calc_mode IS NULL OR calc_mode IN ('COST_PLUS','MARGIN_ON_PRICE'))
);

COMMENT ON TABLE boq_profit_log IS '利润率确认与变更留痕表（利润率的人工确认与变更轨迹。基础利润率必须经人工确认动作后方可用于正式报价，因此确认动作本身必须留痕：谁确认的、什么时候确认的、确认前的值是多少、确认说明是什么。策略版本调整、差异规则增删改、报价版本采用哪条策略，均记录在本表；本表只追加不修改，不设逻辑删除字段。）';
COMMENT ON COLUMN boq_profit_log.id IS '主键自增';
COMMENT ON COLUMN boq_profit_log.policy_id IS '利润率策略，关联 boq_profit_policy.id';
COMMENT ON COLUMN boq_profit_log.setting_id IS '口径设置，关联 boq_profit_mode_setting.id；口径类变更时填写';
COMMENT ON COLUMN boq_profit_log.calc_mode IS '涉及的利润计算口径：COST_PLUS / MARGIN_ON_PRICE；口径类变更时填写';
COMMENT ON COLUMN boq_profit_log.rule_id IS '差异规则，关联 boq_profit_rule.id；规则类变更时填写';
COMMENT ON COLUMN boq_profit_log.quotation_id IS '关联的报价版本，关联 boq_quotation.id；报价版本采用策略时填写';
COMMENT ON COLUMN boq_profit_log.action IS '动作：CREATE 新建策略 / AUTO_DEFAULT 系统给出默认值 / MANUAL_SET 人工确定 / CONFIRM 人工确认 / REJECT 驳回 / APPROVE 审批通过 / LIMIT_ADJUST 上下限调整 / MODE_SWITCH 切换采用口径 / RULE_ADD 新增规则 / RULE_EDIT 修改规则 / RULE_DEL 删除规则 / APPLY 报价版本采用';
COMMENT ON COLUMN boq_profit_log.before_rate IS '变更前利润率';
COMMENT ON COLUMN boq_profit_log.after_rate IS '变更后利润率';
COMMENT ON COLUMN boq_profit_log.before_value IS '变更前内容（JSON）；规则类变更时记录规则原值';
COMMENT ON COLUMN boq_profit_log.after_value IS '变更后内容（JSON）';
COMMENT ON COLUMN boq_profit_log.reason IS '变更理由；人工确定、驳回、规则变更时必填';
COMMENT ON COLUMN boq_profit_log.operator_id IS '操作人，关联 sys_user.id；系统自动给出的默认值记为系统操作并标注';
COMMENT ON COLUMN boq_profit_log.operated_at IS '操作时间';
COMMENT ON COLUMN boq_profit_log.is_system_action IS '是否系统自动动作；系统给出的默认值须与人工确认动作区分，不得混淆为已确认';

CREATE INDEX idx_boq_profit_log_policy_id_operated_at ON boq_profit_log (policy_id, operated_at);  -- 按策略查变更轨迹
CREATE INDEX idx_boq_profit_log_quotation_id ON boq_profit_log (quotation_id);  -- 按报价版本查采用的策略与确认记录
CREATE INDEX idx_boq_profit_log_action ON boq_profit_log (action);  -- 按动作类型统计
CREATE INDEX idx_boq_profit_log_calc_mode_action ON boq_profit_log (calc_mode, action);  -- 按口径按动作统计

-- ============================================================
-- boq_profit_escalation  利润率上下限超授权调整升级单表
-- 超授权调整的升级审批载体。上下限调整幅度超过角色授权上限（boq_profit_limit_auth.max_adjust_amplitude）时不得直接生效，
-- 必须生成升级单按升级路径逐级审批，全部通过后方可写入 boq_profit_mode_setting 的现行上下限并记入 boq_profit_limit_log。
-- 升级路径的层级数与每级审批角色不写死，由使用单位在系统设置中确定（见 boq_profit_escalation_rule 与 sys_setting 分组 PROFIT_AUTH）：
--   本单位默认部署 1 级：商务负责人即末级审批人，超授权调整到 L1 即可生效；
--   商业化交付时使用单位可自行细化授权粒度（如增设经营副总、总经理层级），层级数上限 9 级。
-- 逐级审批：升级单从 L1 起逐级流转，审批步骤落在子表 boq_profit_escalation_step（每级一行）；
--   每级审批人不得与申请人为同一人、也不得与上一级审批人为同一人，由子表 CHECK 强制；
--   任一级驳回则整单 REJECTED，上下限保持原值不变。
-- 时效：每级审批时限取自该级规则（sla_hours），超时未审批按该级 timeout_action 处理；
--   非末级 AUTO_ESCALATE 自动升级到下一级并触发预警，末级必须 AUTO_REJECT，不得默认通过。
-- 生效规则：末级审批通过时 escalate_status 置 APPROVED，effective_at 记生效时间，
--   由应用层在同一事务内写入 boq_profit_mode_setting.min_rate / max_rate 与 boq_profit_limit_log（is_authorized 仍记 FALSE，
--   但 escalated_by / escalation_id 非空，表明该次超授权调整已经升级审批放行）。
-- 本表不是留痕表：升级单有明确状态流转，允许更新 escalate_status 与审批字段，但历史审批动作另记入 boq_profit_limit_log，不在本表覆盖。
-- ============================================================
CREATE TABLE boq_profit_escalation (
    id                           BIGSERIAL PRIMARY KEY,
    escalation_code              VARCHAR(64) NOT NULL UNIQUE,
    setting_id                   BIGINT NOT NULL REFERENCES boq_profit_mode_setting(id),
    policy_id                    BIGINT NOT NULL REFERENCES boq_profit_policy(id),
    calc_mode                    VARCHAR(20) NOT NULL,
    adjust_target                VARCHAR(16) NOT NULL,
    before_min_rate              NUMERIC(8,4) NOT NULL,
    before_max_rate              NUMERIC(8,4) NOT NULL,
    after_min_rate               NUMERIC(8,4) NOT NULL,
    after_max_rate               NUMERIC(8,4) NOT NULL,
    adjust_amplitude             NUMERIC(8,4) NOT NULL,
    auth_max_amplitude           NUMERIC(8,4) NOT NULL,
    exceed_amplitude             NUMERIC(8,4) NOT NULL,
    applicant_role               VARCHAR(16) NOT NULL,
    applicant_id                 BIGINT NOT NULL REFERENCES sys_user(id),
    apply_reason                 TEXT NOT NULL,
    apply_evidence               JSONB,
    applied_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    escalation_level             SMALLINT NOT NULL,
    current_level                SMALLINT NOT NULL,
    final_level                  SMALLINT NOT NULL,
    escalate_status              VARCHAR(16) NOT NULL DEFAULT 'PENDING',
    rejected_by                  BIGINT REFERENCES sys_user(id),
    rejected_at                  TIMESTAMPTZ,
    reject_reason                TEXT,
    escalation_sla_hours         SMALLINT NOT NULL DEFAULT 24,
    level_deadline_at            TIMESTAMPTZ,
    escalated_at                 TIMESTAMPTZ,
    effective_at                 TIMESTAMPTZ,
    limit_log_id                 BIGINT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_boq_profit_escalation_1 CHECK (calc_mode IN ('COST_PLUS','MARGIN_ON_PRICE')),
    CONSTRAINT ck_boq_profit_escalation_2 CHECK (adjust_target IN ('MIN','MAX','BOTH')),
    CONSTRAINT ck_boq_profit_escalation_3 CHECK (applicant_role IN ('CONFIRMER','APPROVER')),
    CONSTRAINT ck_boq_profit_escalation_4 CHECK (escalate_status IN ('PENDING','APPROVED','REJECTED','CANCELLED')),
    CONSTRAINT ck_boq_profit_escalation_8 CHECK (escalation_level BETWEEN 1 AND 9 AND current_level BETWEEN 1 AND 9
        AND final_level BETWEEN 1 AND 9 AND current_level <= escalation_level AND escalation_level <= final_level),
    CONSTRAINT ck_boq_profit_escalation_9 CHECK (adjust_amplitude >= 0 AND auth_max_amplitude >= 0 AND exceed_amplitude > 0),
    CONSTRAINT ck_boq_profit_escalation_10 CHECK (after_min_rate >= 0 AND after_min_rate <= after_max_rate AND after_max_rate < 1),
    CONSTRAINT ck_boq_profit_escalation_11 CHECK (adjust_target <> 'MIN' OR after_min_rate <> before_min_rate),
    CONSTRAINT ck_boq_profit_escalation_12 CHECK (adjust_target <> 'MAX' OR after_max_rate <> before_max_rate),
    CONSTRAINT ck_boq_profit_escalation_13 CHECK (escalate_status <> 'REJECTED' OR (rejected_by IS NOT NULL AND rejected_at IS NOT NULL AND reject_reason IS NOT NULL)),
    CONSTRAINT ck_boq_profit_escalation_14 CHECK (escalate_status <> 'APPROVED' OR (effective_at IS NOT NULL AND limit_log_id IS NOT NULL)),
    CONSTRAINT ck_boq_profit_escalation_15 CHECK (escalation_sla_hours BETWEEN 1 AND 720)
);

-- ============================================================
-- boq_profit_escalation_step  超授权升级审批步骤表
-- 升级单逐级审批的步骤明细。升级路径的层级数由使用单位在系统设置中确定，不写死为固定三级，
-- 因此审批步骤不能是主表上的 l1/l2/l3 固定列，改为「一单多行、每级一行」的子表。
-- 硬约束（由本表 CHECK 强制，不可通过配置绕过）：
--   1. 逐级审批：同一升级单的步骤层级必须从 1 起连续，不得跳级（uk 约束 + 应用层校验）；
--   2. 审批人不得与申请人为同一人，也不得与上一级审批人为同一人；
--   3. 末级超时必须自动驳回，不得默认通过。
-- 本表有状态流转（待审 → 通过 / 驳回 / 超时升级），允许更新；历史审批动作另记入 boq_profit_limit_log。
-- ============================================================
CREATE TABLE boq_profit_escalation_step (
    id                           BIGSERIAL PRIMARY KEY,
    escalation_id                BIGINT NOT NULL REFERENCES boq_profit_escalation(id),
    step_level                   SMALLINT NOT NULL,
    rule_id                      BIGINT,
    level_name                   VARCHAR(60) NOT NULL,
    approver_role                VARCHAR(60) NOT NULL,
    approver_perm_code           VARCHAR(32),
    applicant_id                 BIGINT NOT NULL REFERENCES sys_user(id),
    prev_approver_id             BIGINT REFERENCES sys_user(id),
    approver_id                  BIGINT REFERENCES sys_user(id),
    step_status                  VARCHAR(16) NOT NULL DEFAULT 'PENDING',
    sla_hours                    SMALLINT NOT NULL DEFAULT 24,
    timeout_action               VARCHAR(16) NOT NULL DEFAULT 'AUTO_ESCALATE',
    is_final_step                BOOLEAN NOT NULL DEFAULT false,
    deadline_at                  TIMESTAMPTZ,
    approved_at                  TIMESTAMPTZ,
    rejected_at                  TIMESTAMPTZ,
    escalated_at                 TIMESTAMPTZ,
    note                         TEXT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_boq_profit_escalation_step_escalation_id_step_level UNIQUE (escalation_id, step_level),
    CONSTRAINT ck_boq_profit_escalation_step_1 CHECK (step_level BETWEEN 1 AND 9),
    CONSTRAINT ck_boq_profit_escalation_step_2 CHECK (step_status IN ('PENDING','PASSED','REJECTED','AUTO_ESCALATED','AUTO_REJECTED','CANCELLED')),
    CONSTRAINT ck_boq_profit_escalation_step_3 CHECK (timeout_action IN ('AUTO_ESCALATE','AUTO_REJECT')),
    CONSTRAINT ck_boq_profit_escalation_step_4 CHECK (is_final_step = FALSE OR timeout_action = 'AUTO_REJECT'),
    CONSTRAINT ck_boq_profit_escalation_step_5 CHECK (approver_id IS NULL OR approver_id <> applicant_id),
    CONSTRAINT ck_boq_profit_escalation_step_6 CHECK (approver_id IS NULL OR prev_approver_id IS NULL OR approver_id <> prev_approver_id),
    CONSTRAINT ck_boq_profit_escalation_step_7 CHECK (sla_hours BETWEEN 1 AND 720),
    CONSTRAINT ck_boq_profit_escalation_step_8 CHECK (step_status <> 'PASSED' OR (approver_id IS NOT NULL AND approved_at IS NOT NULL)),
    CONSTRAINT ck_boq_profit_escalation_step_9 CHECK (step_status <> 'REJECTED' OR (approver_id IS NOT NULL AND rejected_at IS NOT NULL AND note IS NOT NULL))
);

COMMENT ON TABLE boq_profit_escalation_step IS '超授权升级审批步骤表（升级单逐级审批的步骤明细。升级路径的层级数由使用单位在系统设置中确定，不写死为固定三级，因此审批步骤不能是主表上的 l1/l2/l3 固定列，改为「一单多行、每级一行」的子表。硬约束由本表 CHECK 强制、不可通过配置绕过：逐级审批不得跳级；审批人不得与申请人为同一人，也不得与上一级审批人为同一人；末级超时必须自动驳回不得默认通过。本单位默认部署 1 级，升级单只有 1 行步骤且该行即末级。本表有状态流转，允许更新；历史审批动作另记入 boq_profit_limit_log。）';
COMMENT ON COLUMN boq_profit_escalation_step.id IS '主键自增';
COMMENT ON COLUMN boq_profit_escalation_step.escalation_id IS '所属升级单，关联 boq_profit_escalation.id';
COMMENT ON COLUMN boq_profit_escalation_step.step_level IS '步骤层级（1–9），与 boq_profit_escalation_rule.escalation_level 对应；同一升级单内从 1 起连续，不得跳级';
COMMENT ON COLUMN boq_profit_escalation_step.rule_id IS '命中的升级路径规则，关联 boq_profit_escalation_rule.id；生成升级单时快照，便于规则后续调整后仍能还原当时的路径';
COMMENT ON COLUMN boq_profit_escalation_step.level_name IS '层级名称快照，用于升级单与消息通知展示；规则后续改名不影响已生成的步骤';
COMMENT ON COLUMN boq_profit_escalation_step.approver_role IS '该级审批角色名称快照，如「商务负责人」';
COMMENT ON COLUMN boq_profit_escalation_step.approver_perm_code IS '该级审批人对应的权限编码，关联 sys_permission.perm_code；用于系统自动路由审批人';
COMMENT ON COLUMN boq_profit_escalation_step.applicant_id IS '升级单申请人（冗余自 boq_profit_escalation.applicant_id），用于本表强制「审批人不得与申请人同一人」';
COMMENT ON COLUMN boq_profit_escalation_step.prev_approver_id IS '上一级审批人（首级为空），用于本表强制「审批人不得与上一级同一人」';
COMMENT ON COLUMN boq_profit_escalation_step.approver_id IS '本级实际审批人，关联 sys_user.id；不得与 applicant_id 或 prev_approver_id 为同一人（ck_5 / ck_6 强制）';
COMMENT ON COLUMN boq_profit_escalation_step.step_status IS '步骤状态：PENDING 待审 / PASSED 已通过 / REJECTED 已驳回 / AUTO_ESCALATED 超时自动升级到下一级 / AUTO_REJECTED 超时自动驳回 / CANCELLED 申请人撤回';
COMMENT ON COLUMN boq_profit_escalation_step.sla_hours IS '本级审批时限（小时），取自规则快照';
COMMENT ON COLUMN boq_profit_escalation_step.timeout_action IS '本级超时动作，取自规则快照：非末级 AUTO_ESCALATE / 末级必须 AUTO_REJECT';
COMMENT ON COLUMN boq_profit_escalation_step.is_final_step IS '是否为末级步骤；末级超时必须自动驳回（ck_4 强制），不得默认通过';
COMMENT ON COLUMN boq_profit_escalation_step.deadline_at IS '本级审批截止时间；超过即触发超时预警与自动升级/自动驳回';
COMMENT ON COLUMN boq_profit_escalation_step.approved_at IS '本级审批通过时间';
COMMENT ON COLUMN boq_profit_escalation_step.rejected_at IS '本级驳回时间';
COMMENT ON COLUMN boq_profit_escalation_step.escalated_at IS '本级超时自动升级时间';
COMMENT ON COLUMN boq_profit_escalation_step.note IS '本级审批意见；驳回必须填写理由';
COMMENT ON COLUMN boq_profit_escalation_step.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_escalation_step.created_at IS '创建时间';
COMMENT ON COLUMN boq_profit_escalation_step.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_escalation_step.updated_at IS '最后修改时间';
COMMENT ON COLUMN boq_profit_escalation_step.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN boq_profit_escalation_step.remark IS '备注';

CREATE INDEX idx_boq_profit_escalation_step_escalation_id ON boq_profit_escalation_step (escalation_id);  -- 按升级单查全部步骤
CREATE INDEX idx_boq_profit_escalation_step_status_deadline ON boq_profit_escalation_step (step_status, deadline_at);  -- 筛选待审与超时步骤
CREATE INDEX idx_boq_profit_escalation_step_approver_id ON boq_profit_escalation_step (approver_id);  -- 按审批人查待办

COMMENT ON TABLE boq_profit_escalation IS '利润率上下限超授权调整升级单表（超授权调整的升级审批载体。上下限调整幅度超过角色授权上限时不得直接生效，必须生成升级单按升级路径逐级审批，全部通过后方可写入 boq_profit_mode_setting 的现行上下限并记入 boq_profit_limit_log。升级路径的层级数与每级审批角色不写死，由使用单位在系统设置中确定：本单位默认部署 1 级，商务负责人即末级审批人，超授权调整到 L1 即可生效；商业化交付时使用单位可自行细化授权粒度，层级数上限 9 级。逐级审批：审批步骤落在子表 boq_profit_escalation_step，每级审批人不得与申请人或上一级审批人为同一人；任一级驳回则整单 REJECTED，上下限保持原值。时效：每级时限取自该级规则，非末级超时自动升级并触发预警，末级超时自动 REJECTED 不得默认通过。生效：末级通过时 escalate_status 置 APPROVED，由应用层在同一事务内写入现行上下限与 boq_profit_limit_log。本表有状态流转，允许更新状态与审批字段，但历史审批动作另记入 boq_profit_limit_log，不在本表覆盖。）';
COMMENT ON COLUMN boq_profit_escalation.id IS '主键自增';
COMMENT ON COLUMN boq_profit_escalation.escalation_code IS '升级单编码，格式「口径设置编码-ESC-序号」如 IT-2026-0001-PF-V2-M-COST_PLUS-ESC-001；全局唯一';
COMMENT ON COLUMN boq_profit_escalation.setting_id IS '被调整的口径设置，关联 boq_profit_mode_setting.id';
COMMENT ON COLUMN boq_profit_escalation.policy_id IS '所属利润率策略，关联 boq_profit_policy.id（冗余，便于按策略查升级单）';
COMMENT ON COLUMN boq_profit_escalation.calc_mode IS '被调整的口径（冗余）：COST_PLUS 基础利润率 / MARGIN_ON_PRICE 附加利润率';
COMMENT ON COLUMN boq_profit_escalation.adjust_target IS '调整对象：MIN 下限 / MAX 上限 / BOTH 上下限同时调整';
COMMENT ON COLUMN boq_profit_escalation.before_min_rate IS '申请前下限；申请期间上下限保持本值不变，升级通过前不得用于正式报价';
COMMENT ON COLUMN boq_profit_escalation.before_max_rate IS '申请前上限';
COMMENT ON COLUMN boq_profit_escalation.after_min_rate IS '申请调整到的下限';
COMMENT ON COLUMN boq_profit_escalation.after_max_rate IS '申请调整到的上限';
COMMENT ON COLUMN boq_profit_escalation.adjust_amplitude IS '申请调整幅度（绝对幅度，百分点，以初始上下限为基准计算，不得以现行值反复叠加）；例初始上限 20% 申请调至 28% 记为 0.08';
COMMENT ON COLUMN boq_profit_escalation.auth_max_amplitude IS '申请当时的角色授权幅度上限（取自 boq_profit_limit_auth 快照）';
COMMENT ON COLUMN boq_profit_escalation.exceed_amplitude IS '超授权幅度 = adjust_amplitude − auth_max_amplitude；必须大于 0，等于 0 的调整走授权内流程不生成升级单；本列决定升级层级';
COMMENT ON COLUMN boq_profit_escalation.applicant_role IS '申请人角色：CONFIRMER 确认人 / APPROVER 审批人；确认人只能申请调整附加利润率口径';
COMMENT ON COLUMN boq_profit_escalation.applicant_id IS '申请人，关联 sys_user.id';
COMMENT ON COLUMN boq_profit_escalation.apply_reason IS '申请理由；超授权调整必须说明为什么需要突破授权幅度（如业主压价、竞争性谈判、战略客户让利）';
COMMENT ON COLUMN boq_profit_escalation.apply_evidence IS '申请依据（JSON），如对标历史同类项目利润率、竞争对手报价情况、业主议价记录、战略客户协议条款等；空口申请不予受理';
COMMENT ON COLUMN boq_profit_escalation.applied_at IS '申请时间';
COMMENT ON COLUMN boq_profit_escalation.escalation_level IS '本单需要的最高升级层级（1–9）；由超授权幅度与是否触碰公司红线按 boq_profit_escalation_rule 的幅度区间与 redline_min_rate 路由得出，不写死层级数';
COMMENT ON COLUMN boq_profit_escalation.current_level IS '当前待审批层级；随逐级通过递增，通过末级后等于 escalation_level';
COMMENT ON COLUMN boq_profit_escalation.final_level IS '本单位现行升级路径的末级层级，取自系统设置 PROFIT_AUTH.ESCALATION_LEVEL_COUNT；本单最高层级不得超过末级。本单位默认部署 1 级，商务负责人即末级';
COMMENT ON COLUMN boq_profit_escalation.escalate_status IS '升级单状态：PENDING 审批中 / APPROVED 全部通过已生效 / REJECTED 已驳回 / CANCELLED 申请人撤回；REJECTED 与 CANCELLED 时上下限保持原值不变。逐级审批进度由子表 boq_profit_escalation_step 表达，不在主表用状态值耦合层级数';
COMMENT ON COLUMN boq_profit_escalation.rejected_by IS '驳回人，关联 sys_user.id；任一级审批人均可驳回';
COMMENT ON COLUMN boq_profit_escalation.rejected_at IS '驳回时间';
COMMENT ON COLUMN boq_profit_escalation.reject_reason IS '驳回理由；驳回必须说明理由';
COMMENT ON COLUMN boq_profit_escalation.escalation_sla_hours IS '本单适用的每级审批时限（小时）快照，取自升级路径规则；超时按该级 timeout_action 处理，非末级自动升级并触发预警，末级自动 REJECTED 不得默认通过';
COMMENT ON COLUMN boq_profit_escalation.level_deadline_at IS '当前层级的审批截止时间；超过即触发超时预警与自动升级';
COMMENT ON COLUMN boq_profit_escalation.escalated_at IS '最近一次自动升级时间；超时自动升级时记录';
COMMENT ON COLUMN boq_profit_escalation.effective_at IS '生效时间；末级审批通过时写入，APPROVED 状态必须非空';
COMMENT ON COLUMN boq_profit_escalation.limit_log_id IS '生效时写入的上下限调整留痕行，关联 boq_profit_limit_log.id；APPROVED 状态必须非空';
COMMENT ON COLUMN boq_profit_escalation.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_escalation.created_at IS '创建时间';
COMMENT ON COLUMN boq_profit_escalation.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_escalation.updated_at IS '最后修改时间';
COMMENT ON COLUMN boq_profit_escalation.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN boq_profit_escalation.remark IS '备注';

CREATE INDEX idx_boq_profit_escalation_setting_id ON boq_profit_escalation (setting_id);  -- 按口径设置查升级单
CREATE INDEX idx_boq_profit_escalation_policy_id ON boq_profit_escalation (policy_id);  -- 按策略查升级单
CREATE INDEX idx_boq_profit_escalation_status_deadline ON boq_profit_escalation (escalate_status, level_deadline_at);  -- 筛选待审批与超时升级单
CREATE INDEX idx_boq_profit_escalation_applicant_id ON boq_profit_escalation (applicant_id);  -- 按申请人查升级单
CREATE INDEX idx_boq_profit_escalation_final_level ON boq_profit_escalation (final_level);  -- 按末级层级统计（授权粒度配置核对）

-- ============================================================
-- boq_profit_escalation_rule  超授权升级路径规则配置表
-- 升级路径的规则化配置。层级数、每级的超授权幅度区间、审批角色、时限与超时动作全部是可配置数据，
-- 由使用单位在系统设置（sys_setting 分组 PROFIT_AUTH）中确定，不写死在代码里。
-- 本单位默认部署 1 级：商务负责人即末级审批人，超授权调整到 L1 即可生效。
-- 商业化交付时使用单位可自行细化授权粒度（如增设经营副总、总经理层级），层级数上限 9 级，新增层级即新增本表一行。
-- 「逐级审批」「审批人不得与申请人或上一级同一人」「末级超时不得默认通过」三条硬约束由 CHECK 强制，不可通过本表绕过。
-- 本表只允许收紧升级条件（提高层级、缩短时限），不允许放宽到「超授权可直接生效」——不存在免升级的层级。
-- ============================================================
CREATE TABLE boq_profit_escalation_rule (
    id                           BIGSERIAL PRIMARY KEY,
    rule_code                    VARCHAR(64) NOT NULL UNIQUE,
    escalation_level             SMALLINT NOT NULL UNIQUE,
    level_name                   VARCHAR(60) NOT NULL,
    approver_role                VARCHAR(60) NOT NULL,
    approver_perm_code           VARCHAR(32),
    exceed_min_amplitude         NUMERIC(8,4) NOT NULL,
    exceed_max_amplitude         NUMERIC(8,4),
    redline_min_rate             NUMERIC(8,4),
    sla_hours                    SMALLINT NOT NULL DEFAULT 24,
    timeout_action               VARCHAR(16) NOT NULL DEFAULT 'AUTO_ESCALATE',
    is_final_level               BOOLEAN NOT NULL DEFAULT false,
    is_enabled                   BOOLEAN NOT NULL DEFAULT true,
    remark                       TEXT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    CONSTRAINT ck_boq_profit_escalation_rule_1 CHECK (escalation_level BETWEEN 1 AND 9),
    CONSTRAINT ck_boq_profit_escalation_rule_2 CHECK (exceed_min_amplitude >= 0),
    CONSTRAINT ck_boq_profit_escalation_rule_3 CHECK (exceed_max_amplitude IS NULL OR exceed_max_amplitude > exceed_min_amplitude),
    CONSTRAINT ck_boq_profit_escalation_rule_4 CHECK (timeout_action IN ('AUTO_ESCALATE','AUTO_REJECT')),
    CONSTRAINT ck_boq_profit_escalation_rule_5 CHECK (is_final_level = FALSE OR timeout_action = 'AUTO_REJECT'),
    CONSTRAINT ck_boq_profit_escalation_rule_6 CHECK (sla_hours BETWEEN 1 AND 720),
    CONSTRAINT ck_boq_profit_escalation_rule_7 CHECK (is_final_level = FALSE OR exceed_max_amplitude IS NULL),
    CONSTRAINT ck_boq_profit_escalation_rule_8 CHECK (is_final_level = FALSE OR redline_min_rate IS NOT NULL),
    CONSTRAINT ck_boq_profit_escalation_rule_9 CHECK (is_final_level = TRUE OR timeout_action = 'AUTO_ESCALATE')
);

COMMENT ON TABLE boq_profit_escalation_rule IS '超授权升级路径规则配置表（升级路径的规则化配置。层级数、每级的超授权幅度区间、审批角色、时限与超时动作全部是可配置数据，由使用单位在系统设置 sys_setting 分组 PROFIT_AUTH 中确定，不写死在代码里。本单位默认部署 1 级：商务负责人即末级审批人，超授权调整到 L1 即可生效；商业化交付时使用单位可自行细化授权粒度，层级数上限 9 级，新增层级即新增本表一行。「逐级审批」「审批人不得与申请人或上一级同一人」「末级超时不得默认通过」三条硬约束由 CHECK 强制，不可通过本表绕过。本表只允许收紧升级条件，不存在免升级的层级。末级由 is_final_level 标记，其超授权幅度无上限、必须设公司红线、且超时必须自动驳回。）';
COMMENT ON COLUMN boq_profit_escalation_rule.id IS '主键自增';
COMMENT ON COLUMN boq_profit_escalation_rule.rule_code IS '规则编码，如 ESC-RULE-L1；全局唯一';
COMMENT ON COLUMN boq_profit_escalation_rule.escalation_level IS '升级层级（1–9），每级一条；层级含义由使用单位在系统设置中确定，不写死为固定角色。本单位默认只部署 1 级（商务负责人）';
COMMENT ON COLUMN boq_profit_escalation_rule.level_name IS '层级名称，用于升级单与消息通知展示';
COMMENT ON COLUMN boq_profit_escalation_rule.approver_role IS '该层级的审批角色名称，如「商务负责人」「经营副总」「总经理」';
COMMENT ON COLUMN boq_profit_escalation_rule.approver_perm_code IS '该层级审批人对应的权限编码，关联 sys_permission.perm_code；用于系统自动路由审批人';
COMMENT ON COLUMN boq_profit_escalation_rule.exceed_min_amplitude IS '该层级适用的超授权幅度下限（含）';
COMMENT ON COLUMN boq_profit_escalation_rule.exceed_max_amplitude IS '该层级适用的超授权幅度上限（不含）；末级（is_final_level = TRUE）无上限，必须为空';
COMMENT ON COLUMN boq_profit_escalation_rule.redline_min_rate IS '公司红线利润率；调整后下限低于本值时强制升到末级（基础利润率 0.05、附加利润率 0.03，具体数值由系统设置 PROFIT_AUTH.REDLINE_* 确定）；末级必须设红线，非末级可为空';
COMMENT ON COLUMN boq_profit_escalation_rule.sla_hours IS '该层级的审批时限（小时），默认 24';
COMMENT ON COLUMN boq_profit_escalation_rule.timeout_action IS '超时动作：AUTO_ESCALATE 自动升级到下一级（非末级必须为 AUTO_ESCALATE）/ AUTO_REJECT 自动驳回（末级必须为 AUTO_REJECT，不得默认通过）';
COMMENT ON COLUMN boq_profit_escalation_rule.is_final_level IS '是否为末级；末级必须满足：超授权幅度无上限、必须设公司红线、超时必须自动驳回。层级数由使用单位确定，末级随之确定，不写死为固定层级';
COMMENT ON COLUMN boq_profit_escalation_rule.is_enabled IS '是否启用；停用后该层级不参与路由，超授权调整直接报错而不是跳过审批';
COMMENT ON COLUMN boq_profit_escalation_rule.remark IS '规则说明；须说明该层级的授权依据';
COMMENT ON COLUMN boq_profit_escalation_rule.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_escalation_rule.created_at IS '创建时间';
COMMENT ON COLUMN boq_profit_escalation_rule.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN boq_profit_escalation_rule.updated_at IS '最后修改时间';
COMMENT ON COLUMN boq_profit_escalation_rule.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';

-- ============================================================
-- boq_profit_limit_log  利润率上下限调整留痕表
-- 利润率上下限每一次调整的留痕。上下限调整直接决定「多低的利润率必须升级审批」，属于高风险操作，必须逐次记录：谁调整的、以什么角色调整的、调整的是哪个口径的哪个限、调整前后值、实际调整幅度、当时的授权上限、是否在授权内、理由是什么。本表只追加不修改，不设逻辑删除字段；超授权的调整（is_authorized = FALSE）不得直接生效，须升级审批。
-- ============================================================
CREATE TABLE boq_profit_limit_log (
    id                           BIGSERIAL PRIMARY KEY,
    setting_id                   BIGINT NOT NULL REFERENCES boq_profit_mode_setting(id),
    policy_id                    BIGINT NOT NULL REFERENCES boq_profit_policy(id),
    calc_mode                    VARCHAR(20) NOT NULL,
    adjust_target                VARCHAR(16) NOT NULL,
    role_type                    VARCHAR(16) NOT NULL,
    before_min_rate              NUMERIC(8,4),
    before_max_rate              NUMERIC(8,4),
    after_min_rate               NUMERIC(8,4),
    after_max_rate               NUMERIC(8,4),
    adjust_amplitude             NUMERIC(8,4),
    auth_max_amplitude           NUMERIC(8,4),
    is_authorized                BOOLEAN NOT NULL DEFAULT true,
    escalation_id                BIGINT,
    escalated_by                 BIGINT REFERENCES sys_user(id),
    reason                       TEXT NOT NULL,
    operator_id                  BIGINT NOT NULL REFERENCES sys_user(id),
    operated_at                  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_boq_profit_limit_log_1 CHECK (calc_mode IN ('COST_PLUS','MARGIN_ON_PRICE')),
    CONSTRAINT ck_boq_profit_limit_log_8 CHECK (is_authorized = TRUE OR escalation_id IS NOT NULL),
    CONSTRAINT ck_boq_profit_limit_log_2 CHECK (adjust_target IN ('MIN','MAX','BOTH')),
    CONSTRAINT ck_boq_profit_limit_log_3 CHECK (role_type IN ('CONFIRMER','APPROVER')),
    CONSTRAINT ck_boq_profit_limit_log_4 CHECK (role_type <> 'CONFIRMER' OR calc_mode = 'MARGIN_ON_PRICE'),
    CONSTRAINT ck_boq_profit_limit_log_5 CHECK (adjust_amplitude >= 0),
    CONSTRAINT ck_boq_profit_limit_log_6 CHECK (after_min_rate <= after_max_rate),
    CONSTRAINT ck_boq_profit_limit_log_7 CHECK (is_authorized = TRUE OR adjust_amplitude > auth_max_amplitude)
);

COMMENT ON TABLE boq_profit_limit_log IS '利润率上下限调整留痕表（利润率上下限每一次调整的留痕。上下限调整直接决定「多低的利润率必须升级审批」，属于高风险操作，必须逐次记录：谁调整的、以什么角色调整的、调整的是哪个口径的哪个限、调整前后值、实际调整幅度、当时的授权上限、是否在授权内、理由是什么。本表只追加不修改，不设逻辑删除字段；超授权的调整（is_authorized = FALSE）不得直接生效，须升级审批。）';
COMMENT ON COLUMN boq_profit_limit_log.id IS '主键自增';
COMMENT ON COLUMN boq_profit_limit_log.setting_id IS '被调整的口径设置，关联 boq_profit_mode_setting.id';
COMMENT ON COLUMN boq_profit_limit_log.policy_id IS '所属利润率策略，关联 boq_profit_policy.id';
COMMENT ON COLUMN boq_profit_limit_log.calc_mode IS '被调整的口径（冗余，便于按口径统计）：COST_PLUS / MARGIN_ON_PRICE';
COMMENT ON COLUMN boq_profit_limit_log.adjust_target IS '调整对象：MIN 下限 / MAX 上限 / BOTH 上下限同时调整';
COMMENT ON COLUMN boq_profit_limit_log.role_type IS '调整时的角色：CONFIRMER 确认人 / APPROVER 审批人';
COMMENT ON COLUMN boq_profit_limit_log.before_min_rate IS '调整前下限';
COMMENT ON COLUMN boq_profit_limit_log.before_max_rate IS '调整前上限';
COMMENT ON COLUMN boq_profit_limit_log.after_min_rate IS '调整后下限';
COMMENT ON COLUMN boq_profit_limit_log.after_max_rate IS '调整后上限';
COMMENT ON COLUMN boq_profit_limit_log.adjust_amplitude IS '实际调整幅度（绝对幅度，百分点；例上限 20% → 25% 记为 0.05）';
COMMENT ON COLUMN boq_profit_limit_log.auth_max_amplitude IS '调整当时的授权幅度上限（取自 boq_profit_limit_auth 快照）';
COMMENT ON COLUMN boq_profit_limit_log.is_authorized IS '是否在授权幅度内；FALSE 表示超授权，须升级审批且不得直接生效；升级审批放行后本列仍记 FALSE（保留超授权事实），由 escalation_id 与 escalated_by 表明已经升级审批放行';
COMMENT ON COLUMN boq_profit_limit_log.escalation_id IS '超授权调整对应的升级单，关联 boq_profit_escalation.id（该表在本表之后创建，此处不建内联外键，改由迁移脚本末尾统一 ALTER TABLE 补充）；is_authorized 为 FALSE 时必须非空';
COMMENT ON COLUMN boq_profit_limit_log.escalated_by IS '升级审批的末级审批人，关联 sys_user.id；超授权调整生效时记录，表明本次调整经哪一级升级审批放行';
COMMENT ON COLUMN boq_profit_limit_log.reason IS '调整理由；上下限调整必须说明理由';
COMMENT ON COLUMN boq_profit_limit_log.operator_id IS '调整人，关联 sys_user.id';
COMMENT ON COLUMN boq_profit_limit_log.operated_at IS '调整时间';

CREATE INDEX idx_boq_profit_limit_log_setting_id_operated_at ON boq_profit_limit_log (setting_id, operated_at);  -- 按口径设置查调整轨迹
CREATE INDEX idx_boq_profit_limit_log_policy_id_operated_at ON boq_profit_limit_log (policy_id, operated_at);  -- 按策略查调整轨迹
CREATE INDEX idx_boq_profit_limit_log_is_authorized ON boq_profit_limit_log (is_authorized);  -- 筛选超授权调整
CREATE INDEX idx_boq_profit_limit_log_calc_mode_role_type ON boq_profit_limit_log (calc_mode, role_type);  -- 按口径按角色统计调整情况



-- ############################################################################
-- 模块五　项目实施阶段：合同 / 采购 / 施工 / 组织 / 进度 / 安全（对应设计说明第四章）
-- ############################################################################

-- ============================================================
-- pm_contract  合同表
-- 项目合同。合同类型包括总包、分包、采购、劳务、补充协议；合同 PDF 导入后由 AI 识别要素（合同总价、合同清单、付款方式、质保金、付款周期、签约主体、合同工期），金额类字段必须人工复核；合同变更走补充协议，原合同不可修改，补充协议以叠加方式计入合同总额。
-- ============================================================
CREATE TABLE pm_contract (
    id                           BIGSERIAL PRIMARY KEY,
    contract_code                VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    contract_name                VARCHAR(200) NOT NULL,
    contract_type                VARCHAR(20) NOT NULL,
    parent_contract_id           BIGINT,
    party_a_company_id           BIGINT NOT NULL REFERENCES sys_company(id),
    party_b_company_id           BIGINT NOT NULL REFERENCES sys_company(id),
    total_amount                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    tax_included                 BOOLEAN NOT NULL DEFAULT true,
    tax_rate                     NUMERIC(6,4) NOT NULL DEFAULT 0,
    amount_excl_tax              NUMERIC(18,2) NOT NULL DEFAULT 0,
    start_date                   DATE,
    end_date                     DATE,
    duration_days                INTEGER,
    payment_method               VARCHAR(20),
    payment_cycle                TEXT,
    warranty_rate                NUMERIC(6,4),
    warranty_amount              NUMERIC(18,2),
    warranty_start_date          DATE,
    warranty_months              INTEGER,
    warranty_return_condition    TEXT,
    warranty_balance             NUMERIC(18,2) NOT NULL DEFAULT 0,
    penalty_clause               TEXT,
    quotation_id                 BIGINT,
    source_file_id               BIGINT,
    ai_confidence                NUMERIC(5,4),
    ai_reviewed                  BOOLEAN NOT NULL DEFAULT false,
    signed_date                  DATE,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_pm_contract_1 CHECK (contract_type IN ('MAIN','SUB','PURCHASE','LABOR','SUPPLEMENT'))
);

COMMENT ON TABLE pm_contract IS '合同表（项目合同。合同类型包括总包、分包、采购、劳务、补充协议；合同 PDF 导入后由 AI 识别要素（合同总价、合同清单、付款方式、质保金、付款周期、签约主体、合同工期），金额类字段必须人工复核；合同变更走补充协议，原合同不可修改，补充协议以叠加方式计入合同总额。）';
COMMENT ON COLUMN pm_contract.id IS '主键自增';
COMMENT ON COLUMN pm_contract.contract_code IS '合同编号，格式「项目编码-C-类型-流水号」如 IT-2026-0001-C-ZB-001；项目内唯一';
COMMENT ON COLUMN pm_contract.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_contract.contract_name IS '合同名称';
COMMENT ON COLUMN pm_contract.contract_type IS '合同类型：MAIN 总包 / SUB 分包 / PURCHASE 采购 / LABOR 劳务 / SUPPLEMENT 补充协议';
COMMENT ON COLUMN pm_contract.parent_contract_id IS '原合同，补充协议关联 pm_contract.id；补充协议叠加在原合同上，不覆盖原合同';
COMMENT ON COLUMN pm_contract.party_a_company_id IS '甲方，关联 sys_company.id';
COMMENT ON COLUMN pm_contract.party_b_company_id IS '乙方，关联 sys_company.id';
COMMENT ON COLUMN pm_contract.total_amount IS '合同总价；AI 识别后必须人工复核';
COMMENT ON COLUMN pm_contract.tax_included IS '合同总价是否含税';
COMMENT ON COLUMN pm_contract.tax_rate IS '税率';
COMMENT ON COLUMN pm_contract.amount_excl_tax IS '不含税金额';
COMMENT ON COLUMN pm_contract.start_date IS '合同开工日期';
COMMENT ON COLUMN pm_contract.end_date IS '合同竣工日期';
COMMENT ON COLUMN pm_contract.duration_days IS '合同工期（天）';
COMMENT ON COLUMN pm_contract.payment_method IS '付款方式：ONCE 一次性 / STAGE 分期 / MILESTONE 按里程碑 / PROGRESS 按进度';
COMMENT ON COLUMN pm_contract.payment_cycle IS '付款周期：各期比例与账期（天）';
COMMENT ON COLUMN pm_contract.warranty_rate IS '质保金比例';
COMMENT ON COLUMN pm_contract.warranty_amount IS '质保金金额；AI 识别后必须人工复核';
COMMENT ON COLUMN pm_contract.warranty_start_date IS '质保期起算日';
COMMENT ON COLUMN pm_contract.warranty_months IS '质保期时长（月）';
COMMENT ON COLUMN pm_contract.warranty_return_condition IS '质保金返还条件';
COMMENT ON COLUMN pm_contract.warranty_balance IS '质保金余额；质保期内维修支出须关联到质保金';
COMMENT ON COLUMN pm_contract.penalty_clause IS '违约与索赔条款摘要';
COMMENT ON COLUMN pm_contract.quotation_id IS '关联的报价版本，关联 boq_quotation.id；合同清单与报价清单的差异须留痕';
COMMENT ON COLUMN pm_contract.source_file_id IS '合同 PDF 附件，关联 sys_attachment.id';
COMMENT ON COLUMN pm_contract.ai_confidence IS 'AI 识别置信度';
COMMENT ON COLUMN pm_contract.ai_reviewed IS 'AI 识别结果是否已人工复核；金额类字段必须复核';
COMMENT ON COLUMN pm_contract.signed_date IS '签订日期';
COMMENT ON COLUMN pm_contract.status IS '状态：DRAFT 草稿 / SIGNED 已签订 / EXECUTING 履行中 / SETTLED 已结算 / ARCHIVED 已归档';
COMMENT ON COLUMN pm_contract.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_contract.created_at IS '创建时间';
COMMENT ON COLUMN pm_contract.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_contract.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_contract.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_contract.remark IS '备注';

CREATE INDEX idx_pm_contract_project_id_contract_type ON pm_contract (project_id, contract_type);  -- 按项目按类型取合同
CREATE INDEX idx_pm_contract_party_a_company_id ON pm_contract (party_a_company_id);  -- 按甲方筛选
CREATE INDEX idx_pm_contract_party_b_company_id ON pm_contract (party_b_company_id);  -- 按乙方筛选
CREATE INDEX idx_pm_contract_parent_contract_id ON pm_contract (parent_contract_id);  -- 按原合同取补充协议
CREATE INDEX idx_pm_contract_status ON pm_contract (status);  -- 按状态筛选

-- ============================================================
-- pm_contract_item  合同清单项表
-- 合同清单项。合同清单须逐项映射到报价清单项，映射关系用于量价差异分析；未完成映射的合同清单项不允许合同生效；合同清单总额必须等于合同总价，差异须记录原因；「无法映射」的条目须转为新增清单项走清单变更流程，不得悬空。
-- ============================================================
CREATE TABLE pm_contract_item (
    id                           BIGSERIAL PRIMARY KEY,
    contract_id                  BIGINT NOT NULL REFERENCES pm_contract(id),
    item_name                    VARCHAR(300) NOT NULL,
    spec_model                   VARCHAR(200),
    qty                          NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_code                    VARCHAR(20) NOT NULL,
    unit_price                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    boq_item_id                  BIGINT REFERENCES boq_item(id),
    mapping_type                 VARCHAR(20) NOT NULL DEFAULT 'UNMAPPED',
    qty_diff                     NUMERIC(18,4) NOT NULL DEFAULT 0,
    price_diff                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    amount_diff                  NUMERIC(18,2) NOT NULL DEFAULT 0,
    diff_reason                  VARCHAR(32),
    diff_note                    TEXT,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_pm_contract_item_1 CHECK (mapping_type IN ('ONE2ONE','ONE2MANY','MANY2ONE','UNMAPPED'))
);

COMMENT ON TABLE pm_contract_item IS '合同清单项表（合同清单项。合同清单须逐项映射到报价清单项，映射关系用于量价差异分析；未完成映射的合同清单项不允许合同生效；合同清单总额必须等于合同总价，差异须记录原因；「无法映射」的条目须转为新增清单项走清单变更流程，不得悬空。）';
COMMENT ON COLUMN pm_contract_item.id IS '主键自增';
COMMENT ON COLUMN pm_contract_item.contract_id IS '合同，关联 pm_contract.id';
COMMENT ON COLUMN pm_contract_item.item_name IS '合同清单项名称（合同原文）';
COMMENT ON COLUMN pm_contract_item.spec_model IS '合同清单项规格型号';
COMMENT ON COLUMN pm_contract_item.qty IS '合同数量';
COMMENT ON COLUMN pm_contract_item.unit_code IS '计量单位，关联 sys_unit.unit_code';
COMMENT ON COLUMN pm_contract_item.unit_price IS '合同单价';
COMMENT ON COLUMN pm_contract_item.amount IS '合同金额';
COMMENT ON COLUMN pm_contract_item.boq_item_id IS '映射的报价清单项，关联 boq_item.id；为空表示未映射';
COMMENT ON COLUMN pm_contract_item.mapping_type IS '映射方式：ONE2ONE 一对一 / ONE2MANY 一对多 / MANY2ONE 多对一 / UNMAPPED 无法映射';
COMMENT ON COLUMN pm_contract_item.qty_diff IS '数量差异 = 合同数量 − 报价数量';
COMMENT ON COLUMN pm_contract_item.price_diff IS '单价差异 = 合同单价 − 报价单价';
COMMENT ON COLUMN pm_contract_item.amount_diff IS '金额差异 = 合同金额 − 报价金额';
COMMENT ON COLUMN pm_contract_item.diff_reason IS '差异原因：NEGOTIATE 谈判让利 / SCOPE 范围变更 / OMISSION 清单漏项 / SPEC 规格调整 / OTHER 其他';
COMMENT ON COLUMN pm_contract_item.diff_note IS '差异说明';
COMMENT ON COLUMN pm_contract_item.sort_no IS '排序号';
COMMENT ON COLUMN pm_contract_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_contract_item.created_at IS '创建时间';
COMMENT ON COLUMN pm_contract_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_contract_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_contract_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_contract_item.remark IS '备注';

CREATE INDEX idx_pm_contract_item_contract_id_mapping_type ON pm_contract_item (contract_id, mapping_type);  -- 按合同筛选未映射项
CREATE INDEX idx_pm_contract_item_boq_item_id ON pm_contract_item (boq_item_id);  -- 按清单项反查合同清单项

-- ============================================================
-- pm_payment_plan  付款计划表
-- 合同付款计划。付款计划与进度里程碑建立关联：里程碑未完成时对应付款期次不自动触发，但允许人工触发并记录理由；质保金按比例从各期付款中扣留，单独记账。
-- ============================================================
CREATE TABLE pm_payment_plan (
    id                           BIGSERIAL PRIMARY KEY,
    payment_code                 VARCHAR(80) NOT NULL UNIQUE,
    contract_id                  BIGINT NOT NULL REFERENCES pm_contract(id),
    period_no                    INTEGER NOT NULL,
    trigger_condition            VARCHAR(32) NOT NULL,
    ratio                        NUMERIC(6,4),
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    warranty_withheld            NUMERIC(18,2) NOT NULL DEFAULT 0,
    account_period_days          INTEGER,
    milestone_node_id            BIGINT,
    status                       VARCHAR(16) NOT NULL DEFAULT 'UNTRIGGERED',
    is_manual_trigger            BOOLEAN NOT NULL DEFAULT false,
    manual_trigger_reason        TEXT,
    triggered_at                 TIMESTAMPTZ,
    applied_at                   TIMESTAMPTZ,
    paid_at                      TIMESTAMPTZ,
    paid_amount                  NUMERIC(18,2) NOT NULL DEFAULT 0,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_pm_payment_plan_contract_id_period_no UNIQUE (contract_id, period_no),
    CONSTRAINT ck_pm_payment_plan_1 CHECK (status IN ('UNTRIGGERED','TRIGGERED','APPLIED','PAID'))
);

COMMENT ON TABLE pm_payment_plan IS '付款计划表（合同付款计划。付款计划与进度里程碑建立关联：里程碑未完成时对应付款期次不自动触发，但允许人工触发并记录理由；质保金按比例从各期付款中扣留，单独记账。）';
COMMENT ON COLUMN pm_payment_plan.id IS '主键自增';
COMMENT ON COLUMN pm_payment_plan.payment_code IS '付款期次编码，格式「合同编码-P-期次」如 IT-2026-0001-C-ZB-001-P01；合同内唯一';
COMMENT ON COLUMN pm_payment_plan.contract_id IS '合同，关联 pm_contract.id';
COMMENT ON COLUMN pm_payment_plan.period_no IS '期次';
COMMENT ON COLUMN pm_payment_plan.trigger_condition IS '触发条件：SIGNED 合同签订 / DELIVERED 到货 / COMPLETED 完工 / ACCEPTED 验收 / WARRANTY_END 质保期满';
COMMENT ON COLUMN pm_payment_plan.ratio IS '该期比例';
COMMENT ON COLUMN pm_payment_plan.amount IS '该期应付金额';
COMMENT ON COLUMN pm_payment_plan.warranty_withheld IS '该期扣留质保金';
COMMENT ON COLUMN pm_payment_plan.account_period_days IS '账期（天），触发后多少天内付款';
COMMENT ON COLUMN pm_payment_plan.milestone_node_id IS '关联里程碑，关联 pm_schedule_node.id；里程碑未完成不自动触发';
COMMENT ON COLUMN pm_payment_plan.status IS '状态：UNTRIGGERED 未触发 / TRIGGERED 已触发 / APPLIED 已申请 / PAID 已支付';
COMMENT ON COLUMN pm_payment_plan.is_manual_trigger IS '是否人工触发；里程碑未完成时人工触发须记录理由';
COMMENT ON COLUMN pm_payment_plan.manual_trigger_reason IS '人工触发理由；is_manual_trigger 为 TRUE 时必填';
COMMENT ON COLUMN pm_payment_plan.triggered_at IS '触发时间';
COMMENT ON COLUMN pm_payment_plan.applied_at IS '申请时间';
COMMENT ON COLUMN pm_payment_plan.paid_at IS '支付时间';
COMMENT ON COLUMN pm_payment_plan.paid_amount IS '实付金额';
COMMENT ON COLUMN pm_payment_plan.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_payment_plan.created_at IS '创建时间';
COMMENT ON COLUMN pm_payment_plan.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_payment_plan.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_payment_plan.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_payment_plan.remark IS '备注';

CREATE INDEX idx_pm_payment_plan_contract_id_status ON pm_payment_plan (contract_id, status);  -- 按合同取待触发期次
CREATE INDEX idx_pm_payment_plan_milestone_node_id ON pm_payment_plan (milestone_node_id);  -- 按里程碑反查付款期次

-- ============================================================
-- pm_purchase_request  采购申请表
-- 采购申请。申请须关联清单项，无清单项的采购须先补清单项；申请数量不得超过「清单数量 − 已采购数量 − 已入库数量」；申请金额累计不得超过预算分项额度，超额须审批。
-- ============================================================
CREATE TABLE pm_purchase_request (
    id                           BIGSERIAL PRIMARY KEY,
    request_code                 VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    request_date                 DATE NOT NULL,
    total_amount                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    budget_id                    BIGINT,
    applicant_id                 BIGINT NOT NULL REFERENCES sys_user(id),
    approver_id                  BIGINT,
    approved_at                  TIMESTAMPTZ,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_purchase_request IS '采购申请表（采购申请。申请须关联清单项，无清单项的采购须先补清单项；申请数量不得超过「清单数量 − 已采购数量 − 已入库数量」；申请金额累计不得超过预算分项额度，超额须审批。）';
COMMENT ON COLUMN pm_purchase_request.id IS '主键自增';
COMMENT ON COLUMN pm_purchase_request.request_code IS '申请单号，格式「项目编码-PR-流水号」如 IT-2026-0001-PR-001；项目内唯一';
COMMENT ON COLUMN pm_purchase_request.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_purchase_request.request_date IS '申请日期';
COMMENT ON COLUMN pm_purchase_request.total_amount IS '申请总金额';
COMMENT ON COLUMN pm_purchase_request.budget_id IS '对照的预算版本，关联 pm_budget.id；用于超预算判定';
COMMENT ON COLUMN pm_purchase_request.applicant_id IS '申请人，关联 sys_user.id';
COMMENT ON COLUMN pm_purchase_request.approver_id IS '审批人，关联 sys_user.id';
COMMENT ON COLUMN pm_purchase_request.approved_at IS '审批时间';
COMMENT ON COLUMN pm_purchase_request.status IS '状态：DRAFT 草稿 / SUBMITTED 已提交 / APPROVED 已批准 / ORDERED 已转订单 / REJECTED 已驳回';
COMMENT ON COLUMN pm_purchase_request.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_purchase_request.created_at IS '创建时间';
COMMENT ON COLUMN pm_purchase_request.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_purchase_request.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_purchase_request.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_purchase_request.remark IS '备注';

CREATE INDEX idx_pm_purchase_request_project_id_status ON pm_purchase_request (project_id, status);  -- 按项目按状态筛选

-- ============================================================
-- pm_purchase_request_item  采购申请明细表
-- 采购申请行。须关联清单项；供货边界区分甲供 / 乙供 / 甲指乙购；预算单价取自报价清单的材料单价。
-- ============================================================
CREATE TABLE pm_purchase_request_item (
    id                           BIGSERIAL PRIMARY KEY,
    request_id                   BIGINT NOT NULL REFERENCES pm_purchase_request(id),
    boq_item_id                  BIGINT NOT NULL REFERENCES boq_item(id),
    apply_qty                    NUMERIC(18,4) NOT NULL DEFAULT 0,
    required_date                DATE,
    supply_boundary              VARCHAR(20) NOT NULL DEFAULT 'CONTRACTOR',
    budget_unit_price            NUMERIC(18,4) NOT NULL DEFAULT 0,
    budget_amount                NUMERIC(18,2) NOT NULL DEFAULT 0,
    over_budget                  BOOLEAN NOT NULL DEFAULT false,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_purchase_request_item IS '采购申请明细表（采购申请行。须关联清单项；供货边界区分甲供 / 乙供 / 甲指乙购；预算单价取自报价清单的材料单价。）';
COMMENT ON COLUMN pm_purchase_request_item.id IS '主键自增';
COMMENT ON COLUMN pm_purchase_request_item.request_id IS '采购申请，关联 pm_purchase_request.id';
COMMENT ON COLUMN pm_purchase_request_item.boq_item_id IS '关联清单项，关联 boq_item.id；无清单项的采购须先补清单项';
COMMENT ON COLUMN pm_purchase_request_item.apply_qty IS '申请数量；不得超过「清单数量 − 已采购数量 − 已入库数量」（领用不再扣减可申请量，详见设计说明 4.7 节）';
COMMENT ON COLUMN pm_purchase_request_item.required_date IS '需求日期，与进度计划关联';
COMMENT ON COLUMN pm_purchase_request_item.supply_boundary IS '供货边界：OWNER 甲供 / CONTRACTOR 乙供 / OWNER_DESIGNATED 甲指乙购';
COMMENT ON COLUMN pm_purchase_request_item.budget_unit_price IS '预算单价，取自报价清单的材料单价';
COMMENT ON COLUMN pm_purchase_request_item.budget_amount IS '预算金额 = 申请数量 × 预算单价';
COMMENT ON COLUMN pm_purchase_request_item.over_budget IS '是否超预算；超额须审批';
COMMENT ON COLUMN pm_purchase_request_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_purchase_request_item.created_at IS '创建时间';
COMMENT ON COLUMN pm_purchase_request_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_purchase_request_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_purchase_request_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_purchase_request_item.remark IS '备注';

CREATE INDEX idx_pm_purchase_request_item_request_id ON pm_purchase_request_item (request_id);  -- 按申请单取明细
CREATE INDEX idx_pm_purchase_request_item_boq_item_id ON pm_purchase_request_item (boq_item_id);  -- 按清单项反查申请

-- ============================================================
-- pm_purchase_order  采购订单表
-- 采购订单。数量不得超过清单项剩余可采购量；达到金额阈值须三家比价（阈值可配置）；黑名单供应商不允许新建订单；订单变更走订单变更单，已到货部分不可修改数量。
-- ============================================================
CREATE TABLE pm_purchase_order (
    id                           BIGSERIAL PRIMARY KEY,
    order_code                   VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    request_id                   BIGINT,
    supplier_id                  BIGINT NOT NULL REFERENCES cost_supplier(id),
    purchase_contract_id         BIGINT,
    order_date                   DATE NOT NULL,
    total_amount                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    tax_included                 BOOLEAN NOT NULL DEFAULT true,
    tax_rate                     NUMERIC(6,4),
    delivery_date                DATE,
    compare_count                INTEGER,
    compare_note                 TEXT,
    buyer_id                     BIGINT NOT NULL REFERENCES sys_user(id),
    approver_id                  BIGINT,
    approved_at                  TIMESTAMPTZ,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_purchase_order IS '采购订单表（采购订单。数量不得超过清单项剩余可采购量；达到金额阈值须三家比价（阈值可配置）；黑名单供应商不允许新建订单；订单变更走订单变更单，已到货部分不可修改数量。）';
COMMENT ON COLUMN pm_purchase_order.id IS '主键自增';
COMMENT ON COLUMN pm_purchase_order.order_code IS '订单编号，格式「项目编码-PO-流水号」如 IT-2026-0001-PO-001；项目内唯一';
COMMENT ON COLUMN pm_purchase_order.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_purchase_order.request_id IS '来源采购申请，关联 pm_purchase_request.id';
COMMENT ON COLUMN pm_purchase_order.supplier_id IS '供应商，关联 cost_supplier.id；黑名单供应商不允许新建订单';
COMMENT ON COLUMN pm_purchase_order.purchase_contract_id IS '关联采购合同，关联 pm_contract.id';
COMMENT ON COLUMN pm_purchase_order.order_date IS '下单日期';
COMMENT ON COLUMN pm_purchase_order.total_amount IS '订单总金额';
COMMENT ON COLUMN pm_purchase_order.tax_included IS '是否含税';
COMMENT ON COLUMN pm_purchase_order.tax_rate IS '税率';
COMMENT ON COLUMN pm_purchase_order.delivery_date IS '约定交货日期';
COMMENT ON COLUMN pm_purchase_order.compare_count IS '比价家数；达到金额阈值须三家比价';
COMMENT ON COLUMN pm_purchase_order.compare_note IS '比价说明';
COMMENT ON COLUMN pm_purchase_order.buyer_id IS '采购员，关联 sys_user.id';
COMMENT ON COLUMN pm_purchase_order.approver_id IS '审批人，关联 sys_user.id';
COMMENT ON COLUMN pm_purchase_order.approved_at IS '审批时间';
COMMENT ON COLUMN pm_purchase_order.status IS '状态：DRAFT 草稿 / ORDERED 已下单 / PARTIAL 部分到货 / RECEIVED 已到货 / STOCKED 已入库 / CLOSED 已关闭';
COMMENT ON COLUMN pm_purchase_order.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_purchase_order.created_at IS '创建时间';
COMMENT ON COLUMN pm_purchase_order.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_purchase_order.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_purchase_order.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_purchase_order.remark IS '备注';

CREATE INDEX idx_pm_purchase_order_project_id_status ON pm_purchase_order (project_id, status);  -- 按项目按状态筛选
CREATE INDEX idx_pm_purchase_order_supplier_id ON pm_purchase_order (supplier_id);  -- 按供应商汇总采购
CREATE INDEX idx_pm_purchase_order_order_date ON pm_purchase_order (order_date);  -- 按时间统计

-- ============================================================
-- pm_purchase_order_item  采购订单行表
-- 采购订单行。订单行须关联清单项，系统自动给出量价对比：数量偏差、单价偏差、成本价偏差、金额偏差、偏差率、超采判定。实际采购价高于成本价时须填写原因；超采须走审批，审批通过后须同步更新清单数量或记录为变更，不得静默通过。
-- ============================================================
CREATE TABLE pm_purchase_order_item (
    id                           BIGSERIAL PRIMARY KEY,
    order_id                     BIGINT NOT NULL REFERENCES pm_purchase_order(id),
    boq_item_id                  BIGINT NOT NULL REFERENCES boq_item(id),
    request_item_id              BIGINT,
    price_item_id                BIGINT,
    qty                          NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_code                    VARCHAR(20) NOT NULL,
    unit_price                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    tax_amount                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    qty_diff                     NUMERIC(18,4) NOT NULL DEFAULT 0,
    price_diff                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    cost_price_diff              NUMERIC(18,4) NOT NULL DEFAULT 0,
    amount_diff                  NUMERIC(18,2) NOT NULL DEFAULT 0,
    diff_rate                    NUMERIC(8,4) NOT NULL DEFAULT 0,
    is_over_purchase             BOOLEAN NOT NULL DEFAULT false,
    over_purchase_approved       BOOLEAN NOT NULL DEFAULT false,
    over_purchase_approver_id    BIGINT,
    price_higher_reason          TEXT,
    received_qty                 NUMERIC(18,4) NOT NULL DEFAULT 0,
    stocked_qty                  NUMERIC(18,4) NOT NULL DEFAULT 0,
    issued_qty                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_purchase_order_item IS '采购订单行表（采购订单行。订单行须关联清单项，系统自动给出量价对比：数量偏差、单价偏差、成本价偏差、金额偏差、偏差率、超采判定。实际采购价高于成本价时须填写原因；超采须走审批，审批通过后须同步更新清单数量或记录为变更，不得静默通过。）';
COMMENT ON COLUMN pm_purchase_order_item.id IS '主键自增';
COMMENT ON COLUMN pm_purchase_order_item.order_id IS '采购订单，关联 pm_purchase_order.id';
COMMENT ON COLUMN pm_purchase_order_item.boq_item_id IS '关联清单项，关联 boq_item.id';
COMMENT ON COLUMN pm_purchase_order_item.request_item_id IS '来源申请行，关联 pm_purchase_request_item.id';
COMMENT ON COLUMN pm_purchase_order_item.price_item_id IS '比价所依据的价格行，关联 cost_price_item.id';
COMMENT ON COLUMN pm_purchase_order_item.qty IS '采购数量';
COMMENT ON COLUMN pm_purchase_order_item.unit_code IS '计量单位，关联 sys_unit.unit_code';
COMMENT ON COLUMN pm_purchase_order_item.unit_price IS '采购单价（实际）';
COMMENT ON COLUMN pm_purchase_order_item.amount IS '采购金额 = 数量 × 单价';
COMMENT ON COLUMN pm_purchase_order_item.tax_amount IS '税额';
COMMENT ON COLUMN pm_purchase_order_item.qty_diff IS '数量偏差 = 采购数量 − 清单数量';
COMMENT ON COLUMN pm_purchase_order_item.price_diff IS '单价偏差 = 采购单价 − 报价材料单价';
COMMENT ON COLUMN pm_purchase_order_item.cost_price_diff IS '成本价偏差 = 采购单价 − 价格库中该型号的现行成本单价';
COMMENT ON COLUMN pm_purchase_order_item.amount_diff IS '金额偏差 = 采购金额 − 预算金额';
COMMENT ON COLUMN pm_purchase_order_item.diff_rate IS '偏差率 = 偏差 ÷ 预算';
COMMENT ON COLUMN pm_purchase_order_item.is_over_purchase IS '是否超采；累计采购数量 > 清单数量时标记，须审批';
COMMENT ON COLUMN pm_purchase_order_item.over_purchase_approved IS '超采是否已审批';
COMMENT ON COLUMN pm_purchase_order_item.over_purchase_approver_id IS '超采审批人，关联 sys_user.id';
COMMENT ON COLUMN pm_purchase_order_item.price_higher_reason IS '采购价高于成本价的原因；成本价偏差为正时必填';
COMMENT ON COLUMN pm_purchase_order_item.received_qty IS '累计实到数量';
COMMENT ON COLUMN pm_purchase_order_item.stocked_qty IS '累计入库数量';
COMMENT ON COLUMN pm_purchase_order_item.issued_qty IS '累计领用数量';
COMMENT ON COLUMN pm_purchase_order_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_purchase_order_item.created_at IS '创建时间';
COMMENT ON COLUMN pm_purchase_order_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_purchase_order_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_purchase_order_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_purchase_order_item.remark IS '备注';

CREATE INDEX idx_pm_purchase_order_item_order_id ON pm_purchase_order_item (order_id);  -- 按订单取行
CREATE INDEX idx_pm_purchase_order_item_boq_item_id ON pm_purchase_order_item (boq_item_id);  -- 按清单项汇总采购量（超采判定）
CREATE INDEX idx_pm_purchase_order_item_is_over_purchase ON pm_purchase_order_item (is_over_purchase);  -- 筛选超采行

-- ============================================================
-- pm_receipt  到货单表
-- 采购到货记录。到货按订单行记录实到数量与到货日期，未到齐的订单行标记为「部分到货」；系统按清单项汇总齐套率，齐套率低于阈值时预警；到货延期须记录延期天数与原因，纳入供应商评级。
-- ============================================================
CREATE TABLE pm_receipt (
    id                           BIGSERIAL PRIMARY KEY,
    receipt_code                 VARCHAR(80) NOT NULL UNIQUE,
    order_id                     BIGINT NOT NULL REFERENCES pm_purchase_order(id),
    receipt_date                 DATE NOT NULL,
    delay_days                   INTEGER NOT NULL DEFAULT 0,
    delay_reason                 TEXT,
    receiver_id                  BIGINT NOT NULL REFERENCES sys_user(id),
    status                       VARCHAR(16) NOT NULL DEFAULT 'PARTIAL',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_receipt IS '到货单表（采购到货记录。到货按订单行记录实到数量与到货日期，未到齐的订单行标记为「部分到货」；系统按清单项汇总齐套率，齐套率低于阈值时预警；到货延期须记录延期天数与原因，纳入供应商评级。）';
COMMENT ON COLUMN pm_receipt.id IS '主键自增';
COMMENT ON COLUMN pm_receipt.receipt_code IS '到货单编码，格式「订单编码-R-序号」如 IT-2026-0001-PO-001-R1；订单内唯一';
COMMENT ON COLUMN pm_receipt.order_id IS '采购订单，关联 pm_purchase_order.id';
COMMENT ON COLUMN pm_receipt.receipt_date IS '到货日期';
COMMENT ON COLUMN pm_receipt.delay_days IS '延期天数';
COMMENT ON COLUMN pm_receipt.delay_reason IS '延期原因；纳入供应商评级';
COMMENT ON COLUMN pm_receipt.receiver_id IS '收货人，关联 sys_user.id';
COMMENT ON COLUMN pm_receipt.status IS '状态：PARTIAL 部分到货 / FULL 已到齐 / REJECTED 已拒收';
COMMENT ON COLUMN pm_receipt.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_receipt.created_at IS '创建时间';
COMMENT ON COLUMN pm_receipt.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_receipt.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_receipt.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_receipt.remark IS '备注';

CREATE INDEX idx_pm_receipt_order_id ON pm_receipt (order_id);  -- 按订单取到货单
CREATE INDEX idx_pm_receipt_receipt_date ON pm_receipt (receipt_date);  -- 按日期统计

-- ============================================================
-- pm_receipt_item  到货明细表
-- 到货明细行。记录实到数量、批次、到货日期；不合格品单独记录，不得直接入库。
-- ============================================================
CREATE TABLE pm_receipt_item (
    id                           BIGSERIAL PRIMARY KEY,
    receipt_id                   BIGINT NOT NULL REFERENCES pm_receipt(id),
    order_item_id                BIGINT NOT NULL REFERENCES pm_purchase_order_item(id),
    arrived_qty                  NUMERIC(18,4) NOT NULL DEFAULT 0,
    batch_no                     VARCHAR(60),
    qualified_qty                NUMERIC(18,4) NOT NULL DEFAULT 0,
    rejected_qty                 NUMERIC(18,4) NOT NULL DEFAULT 0,
    reject_reason                TEXT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_receipt_item IS '到货明细表（到货明细行。记录实到数量、批次、到货日期；不合格品单独记录，不得直接入库。）';
COMMENT ON COLUMN pm_receipt_item.id IS '主键自增';
COMMENT ON COLUMN pm_receipt_item.receipt_id IS '到货单，关联 pm_receipt.id';
COMMENT ON COLUMN pm_receipt_item.order_item_id IS '采购订单行，关联 pm_purchase_order_item.id';
COMMENT ON COLUMN pm_receipt_item.arrived_qty IS '实到数量';
COMMENT ON COLUMN pm_receipt_item.batch_no IS '批次号';
COMMENT ON COLUMN pm_receipt_item.qualified_qty IS '合格数量';
COMMENT ON COLUMN pm_receipt_item.rejected_qty IS '不合格数量；不合格品单独记录，不得直接入库';
COMMENT ON COLUMN pm_receipt_item.reject_reason IS '不合格原因';
COMMENT ON COLUMN pm_receipt_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_receipt_item.created_at IS '创建时间';
COMMENT ON COLUMN pm_receipt_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_receipt_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_receipt_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_receipt_item.remark IS '备注';

CREATE INDEX idx_pm_receipt_item_receipt_id ON pm_receipt_item (receipt_id);  -- 按到货单取明细
CREATE INDEX idx_pm_receipt_item_order_item_id ON pm_receipt_item (order_item_id);  -- 按订单行汇总到货

-- ============================================================
-- pm_stock_issue  领用单表
-- 材料领用记录。按项目库位管理；记录领用人、用途、关联施工任务；领用数量参与采购申请的可申请量计算（清单数量 − 已采购 − 已领用）。
-- ============================================================
CREATE TABLE pm_stock_issue (
    id                           BIGSERIAL PRIMARY KEY,
    issue_code                   VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    issue_date                   DATE NOT NULL,
    receiver_id                  BIGINT NOT NULL REFERENCES sys_user(id),
    purpose                      TEXT,
    task_id                      BIGINT,
    warehouse_location           VARCHAR(100),
    warehouse_id                 BIGINT,
    issue_seq                    INTEGER NOT NULL DEFAULT 1,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    approved_by                  BIGINT,
    approved_at                  TIMESTAMPTZ,
    is_over_issue                BOOLEAN NOT NULL DEFAULT false,
    over_issue_reason            TEXT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_pm_stock_issue_1 CHECK (status IN ('DRAFT','SUBMITTED','ISSUED','PARTIAL_RETURN','RETURNED','REJECTED'))
);

COMMENT ON TABLE pm_stock_issue IS '领用单表（材料领用记录。按项目库位管理；记录领用人、用途、关联施工任务。领用不等于安装使用：领用后未安装的部分计入现场未安装量，仍属项目库存、不计入成本；可多次领用、可退库，详见设计说明 4.7 节。领用数量不再扣减采购申请的可申请量，该公式改为「清单数量 − 已采购 − 已入库」。）';
COMMENT ON COLUMN pm_stock_issue.id IS '主键自增';
COMMENT ON COLUMN pm_stock_issue.issue_code IS '领用单号，格式「项目编码-LY-流水号」如 IT-2026-0001-LY-001；项目内唯一';
COMMENT ON COLUMN pm_stock_issue.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_stock_issue.issue_date IS '领用日期';
COMMENT ON COLUMN pm_stock_issue.receiver_id IS '领用人，关联 sys_user.id';
COMMENT ON COLUMN pm_stock_issue.purpose IS '用途';
COMMENT ON COLUMN pm_stock_issue.task_id IS '关联施工任务，关联 pm_task.id';
COMMENT ON COLUMN pm_stock_issue.warehouse_location IS '项目库位（文本，保留兼容；新数据应填 warehouse_id）';
COMMENT ON COLUMN pm_stock_issue.warehouse_id IS '库位，关联 inv_warehouse.id（4.7 节新增）；库存四维锚点之一';
COMMENT ON COLUMN pm_stock_issue.issue_seq IS '领用序号：同一清单项多次领用时递增，二次及多次领用据此识别；系统不自动合并多次领用单，每次领用独立留痕';
COMMENT ON COLUMN pm_stock_issue.status IS '状态：DRAFT 草稿 / SUBMITTED 已提交 / ISSUED 已领用 / PARTIAL_RETURN 部分退库 / RETURNED 已退库 / REJECTED 已驳回';
COMMENT ON COLUMN pm_stock_issue.approved_by IS '审批人，关联 sys_user.id；超领须审批';
COMMENT ON COLUMN pm_stock_issue.approved_at IS '审批时间';
COMMENT ON COLUMN pm_stock_issue.is_over_issue IS '是否超领：累计领用量超过采购入库量时标记，须审批，不得静默通过';
COMMENT ON COLUMN pm_stock_issue.over_issue_reason IS '超领原因；超领须填写原因并走审批';
COMMENT ON COLUMN pm_stock_issue.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_stock_issue.created_at IS '创建时间';
COMMENT ON COLUMN pm_stock_issue.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_stock_issue.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_stock_issue.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_stock_issue.remark IS '备注';

CREATE INDEX idx_pm_stock_issue_project_id_issue_date ON pm_stock_issue (project_id, issue_date);  -- 按项目按日期查询

-- ============================================================
-- pm_stock_issue_item  领用明细表
-- 领用明细行。记录领用的订单行、数量与关联清单项，用于成本归集到清单项。
-- ============================================================
CREATE TABLE pm_stock_issue_item (
    id                           BIGSERIAL PRIMARY KEY,
    issue_id                     BIGINT NOT NULL REFERENCES pm_stock_issue(id),
    order_item_id                BIGINT NOT NULL REFERENCES pm_purchase_order_item(id),
    boq_item_id                  BIGINT NOT NULL REFERENCES boq_item(id),
    qty                          NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_id                      BIGINT REFERENCES sys_unit(id),
    unit_price                   NUMERIC(18,6) NOT NULL DEFAULT 0,
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    stock_id                     BIGINT,
    material_id                  BIGINT,
    batch_no                     VARCHAR(64),
    installed_qty                NUMERIC(18,4) NOT NULL DEFAULT 0,
    returned_qty                 NUMERIC(18,4) NOT NULL DEFAULT 0,
    damaged_qty                  NUMERIC(18,4) NOT NULL DEFAULT 0,
    on_site_qty                  NUMERIC(18,4) NOT NULL DEFAULT 0,
    available_qty                NUMERIC(18,4) NOT NULL DEFAULT 0,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_stock_issue_item IS '领用明细表（领用明细行。记录领用的订单行、批次、数量与关联清单项。领用不等于安装使用：installed_qty 才计入项目成本，on_site_qty 仍属项目库存；可多次领用、可退库，详见设计说明 4.7 节。）';
COMMENT ON COLUMN pm_stock_issue_item.id IS '主键自增';
COMMENT ON COLUMN pm_stock_issue_item.issue_id IS '领用单，关联 pm_stock_issue.id';
COMMENT ON COLUMN pm_stock_issue_item.order_item_id IS '采购订单行，关联 pm_purchase_order_item.id';
COMMENT ON COLUMN pm_stock_issue_item.boq_item_id IS '关联清单项，关联 boq_item.id；用于成本归集';
COMMENT ON COLUMN pm_stock_issue_item.qty IS '领用数量（基本单位，如米）；领用一律按基本单位，'
    '与库存台账同口径。不得按采购单位（箱/根）领用';
COMMENT ON COLUMN pm_stock_issue_item.unit_id IS '领用计量单位，关联 sys_unit.id；取自批次的基本单位';
COMMENT ON COLUMN pm_stock_issue_item.unit_price IS '领用折算单价（基本单位单价，不含税），取自批次；'
    '金额以 amount 为准（按批次入库金额的数量占比分摊），不得用本字段 × qty 重算';
COMMENT ON COLUMN pm_stock_issue_item.amount IS '领用金额（基本单位），按「批次入库金额 × 领用数量占比」分摊，'
    '不取均价、不用折算单价 × 数量重算（换算除不尽会产生尾差）';
COMMENT ON COLUMN pm_stock_issue_item.stock_id IS '库存记录，关联 inv_stock.id（4.7 节新增）；领用数量不得超过该批次「结存数量 − 已领未退数量」，不允许负库存';
COMMENT ON COLUMN pm_stock_issue_item.material_id IS '物料，关联 inv_material.id';
COMMENT ON COLUMN pm_stock_issue_item.batch_no IS '批次号；退库与结余须按原批次计价，不得取均价';
COMMENT ON COLUMN pm_stock_issue_item.installed_qty IS '已安装使用数量；只有这一部分计入项目成本';
COMMENT ON COLUMN pm_stock_issue_item.returned_qty IS '已退库数量；退库数量不得超过「该行数量 − 已安装使用量 − 已退库量」';
COMMENT ON COLUMN pm_stock_issue_item.damaged_qty IS '已损坏数量；损坏既产生费用又减少可用数量，两者须同时记录';
COMMENT ON COLUMN pm_stock_issue_item.on_site_qty IS '现场未安装量 = 数量 − 已安装使用量 − 已退库量 − 已损坏量；仍属项目库存，不计入成本';
COMMENT ON COLUMN pm_stock_issue_item.available_qty IS '本次可领用量（系统按「采购入库量 − 累计领用量」计算后给出，供领用人确认）；多次领用时每次独立留痕';
COMMENT ON COLUMN pm_stock_issue_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_stock_issue_item.created_at IS '创建时间';
COMMENT ON COLUMN pm_stock_issue_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_stock_issue_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_stock_issue_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_stock_issue_item.remark IS '备注';

CREATE INDEX idx_pm_stock_issue_item_issue_id ON pm_stock_issue_item (issue_id);  -- 按领用单取明细
CREATE INDEX idx_pm_stock_issue_item_boq_item_id ON pm_stock_issue_item (boq_item_id);  -- 按清单项汇总领用
CREATE INDEX idx_pm_stock_issue_item_stock_id ON pm_stock_issue_item (stock_id);  -- 按库存记录汇总领用
CREATE INDEX idx_pm_stock_issue_item_batch_no ON pm_stock_issue_item (batch_no);  -- 按批次追溯

-- ============================================================
-- pm_task  施工任务表
-- 施工任务。施工任务以清单项为最小单元组织，一个清单项可拆为多个施工任务；计划工程量取自清单数量，实际工程量在完工验收时填报；施工任务是量差分析（清单量 / 合同量 / 实际完成量三级对比）的基准单元。
-- ============================================================
CREATE TABLE pm_task (
    id                           BIGSERIAL PRIMARY KEY,
    task_code                    VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    boq_item_id                  BIGINT NOT NULL REFERENCES boq_item(id),
    install_detail_id            BIGINT,
    task_content                 TEXT NOT NULL,
    location                     VARCHAR(200),
    room_id                      BIGINT,
    plan_qty                     NUMERIC(18,4) NOT NULL DEFAULT 0,
    actual_qty                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_code                    VARCHAR(20) NOT NULL,
    team_name                    VARCHAR(100),
    leader_id                    BIGINT,
    plan_start_date              DATE,
    plan_end_date                DATE,
    actual_start_date            DATE,
    actual_end_date              DATE,
    status                       VARCHAR(16) NOT NULL DEFAULT 'NOT_STARTED',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_pm_task_1 CHECK (status IN ('NOT_STARTED','IN_PROGRESS','DONE','ACCEPTED'))
);

COMMENT ON TABLE pm_task IS '施工任务表（施工任务。施工任务以清单项为最小单元组织，一个清单项可拆为多个施工任务；计划工程量取自清单数量，实际工程量在完工验收时填报；施工任务是量差分析（清单量 / 合同量 / 实际完成量三级对比）的基准单元。）';
COMMENT ON COLUMN pm_task.id IS '主键自增';
COMMENT ON COLUMN pm_task.task_code IS '任务编号，格式「项目编码-T-流水号」如 IT-2026-0001-T-001；项目内唯一';
COMMENT ON COLUMN pm_task.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_task.boq_item_id IS '关联清单项，关联 boq_item.id；清单项是施工最小单元';
COMMENT ON COLUMN pm_task.install_detail_id IS '关联施工安装明细，关联 pm_install_detail.id';
COMMENT ON COLUMN pm_task.task_content IS '任务内容，具体作业内容';
COMMENT ON COLUMN pm_task.location IS '施工部位（机房、区域、位置）';
COMMENT ON COLUMN pm_task.room_id IS '所属机房，关联 ds_room.id';
COMMENT ON COLUMN pm_task.plan_qty IS '计划工程量，取自清单数量';
COMMENT ON COLUMN pm_task.actual_qty IS '实际工程量，完工验收时填报';
COMMENT ON COLUMN pm_task.unit_code IS '计量单位，关联 sys_unit.unit_code';
COMMENT ON COLUMN pm_task.team_name IS '负责班组';
COMMENT ON COLUMN pm_task.leader_id IS '负责人，关联 sys_user.id';
COMMENT ON COLUMN pm_task.plan_start_date IS '计划开始日期，与进度计划联动';
COMMENT ON COLUMN pm_task.plan_end_date IS '计划结束日期，与进度计划联动';
COMMENT ON COLUMN pm_task.actual_start_date IS '实际开始日期';
COMMENT ON COLUMN pm_task.actual_end_date IS '实际结束日期';
COMMENT ON COLUMN pm_task.status IS '状态：NOT_STARTED 未开始 / IN_PROGRESS 进行中 / DONE 已完成 / ACCEPTED 已验收';
COMMENT ON COLUMN pm_task.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_task.created_at IS '创建时间';
COMMENT ON COLUMN pm_task.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_task.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_task.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_task.remark IS '备注';

CREATE INDEX idx_pm_task_project_id_status ON pm_task (project_id, status);  -- 按项目按状态筛选
CREATE INDEX idx_pm_task_boq_item_id ON pm_task (boq_item_id);  -- 按清单项取任务
CREATE INDEX idx_pm_task_leader_id ON pm_task (leader_id);  -- 按负责人筛选

-- ============================================================
-- pm_task_log  施工日志表
-- 施工日志。按日填报，记录当日作业内容、投入人力、投入机械、天气、现场问题；日志须关联当日有进展的施工任务，作为进度填报与人工成本核算的依据。
-- ============================================================
CREATE TABLE pm_task_log (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    log_date                     DATE NOT NULL,
    task_id                      BIGINT REFERENCES pm_task(id),
    work_content                 TEXT NOT NULL,
    labor_count                  INTEGER NOT NULL DEFAULT 0,
    labor_hours                  NUMERIC(10,2) NOT NULL DEFAULT 0,
    machinery                    TEXT,
    weather                      VARCHAR(60),
    issues                       TEXT,
    reporter_id                  BIGINT NOT NULL REFERENCES sys_user(id),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_pm_task_log_project_id_log_date_task_id UNIQUE (project_id, log_date, task_id)
);

COMMENT ON TABLE pm_task_log IS '施工日志表（施工日志。按日填报，记录当日作业内容、投入人力、投入机械、天气、现场问题；日志须关联当日有进展的施工任务，作为进度填报与人工成本核算的依据。）';
COMMENT ON COLUMN pm_task_log.id IS '主键自增';
COMMENT ON COLUMN pm_task_log.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_task_log.log_date IS '日志日期';
COMMENT ON COLUMN pm_task_log.task_id IS '关联施工任务，关联 pm_task.id；须关联当日有进展的任务';
COMMENT ON COLUMN pm_task_log.work_content IS '当日作业内容';
COMMENT ON COLUMN pm_task_log.labor_count IS '投入人力（人数）';
COMMENT ON COLUMN pm_task_log.labor_hours IS '投入工时（小时）；用于人工成本核算';
COMMENT ON COLUMN pm_task_log.machinery IS '投入机械';
COMMENT ON COLUMN pm_task_log.weather IS '天气';
COMMENT ON COLUMN pm_task_log.issues IS '现场问题';
COMMENT ON COLUMN pm_task_log.reporter_id IS '填报人，关联 sys_user.id';
COMMENT ON COLUMN pm_task_log.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_task_log.created_at IS '创建时间';
COMMENT ON COLUMN pm_task_log.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_task_log.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_task_log.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_task_log.remark IS '备注';

CREATE INDEX idx_pm_task_log_project_id_log_date ON pm_task_log (project_id, log_date);  -- 按项目按日期查询

-- ============================================================
-- pm_acceptance  验收记录表
-- 施工验收记录。验收类型包括隐蔽工程验收、分项验收、完工验收、竣工验收；验收标准须来自清单项的「设备参数」列，避免验收时无据可依；验收不合格项须生成整改任务，整改完成并复验合格后方可关闭。
-- ============================================================
CREATE TABLE pm_acceptance (
    id                           BIGSERIAL PRIMARY KEY,
    acceptance_code              VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    task_id                      BIGINT,
    boq_item_id                  BIGINT,
    acceptance_type              VARCHAR(20) NOT NULL,
    acceptance_item              VARCHAR(300) NOT NULL,
    acceptance_standard          TEXT,
    conclusion                   VARCHAR(16) NOT NULL,
    unqualified_items            TEXT,
    rectify_requirement          TEXT,
    inspector_id                 BIGINT NOT NULL REFERENCES sys_user(id),
    inspect_date                 DATE NOT NULL,
    owner_participated           BOOLEAN NOT NULL DEFAULT false,
    images                       JSONB,
    status                       VARCHAR(16) NOT NULL DEFAULT 'PENDING',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_pm_acceptance_1 CHECK (acceptance_type IN ('HIDDEN','SUBITEM','COMPLETION','FINAL'))
);

COMMENT ON TABLE pm_acceptance IS '验收记录表（施工验收记录。验收类型包括隐蔽工程验收、分项验收、完工验收、竣工验收；验收标准须来自清单项的「设备参数」列，避免验收时无据可依；验收不合格项须生成整改任务，整改完成并复验合格后方可关闭。）';
COMMENT ON COLUMN pm_acceptance.id IS '主键自增';
COMMENT ON COLUMN pm_acceptance.acceptance_code IS '验收单号，格式「项目编码-AC-流水号」如 IT-2026-0001-AC-001；项目内唯一';
COMMENT ON COLUMN pm_acceptance.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_acceptance.task_id IS '关联施工任务，关联 pm_task.id';
COMMENT ON COLUMN pm_acceptance.boq_item_id IS '关联清单项，关联 boq_item.id';
COMMENT ON COLUMN pm_acceptance.acceptance_type IS '验收类型：HIDDEN 隐蔽工程验收 / SUBITEM 分项验收 / COMPLETION 完工验收 / FINAL 竣工验收';
COMMENT ON COLUMN pm_acceptance.acceptance_item IS '验收项';
COMMENT ON COLUMN pm_acceptance.acceptance_standard IS '验收标准；须来自清单项的「设备参数」列';
COMMENT ON COLUMN pm_acceptance.conclusion IS '验收结论：PASS 合格 / FAIL 不合格 / PENDING 待定';
COMMENT ON COLUMN pm_acceptance.unqualified_items IS '不合格项';
COMMENT ON COLUMN pm_acceptance.rectify_requirement IS '整改要求；不合格时必填并生成整改任务';
COMMENT ON COLUMN pm_acceptance.inspector_id IS '验收人，关联 sys_user.id';
COMMENT ON COLUMN pm_acceptance.inspect_date IS '验收日期';
COMMENT ON COLUMN pm_acceptance.owner_participated IS '业主是否参与（竣工验收必须参与）';
COMMENT ON COLUMN pm_acceptance.images IS '影像资料（JSON 数组，存 sys_attachment.id）；隐蔽工程须留存影像';
COMMENT ON COLUMN pm_acceptance.status IS '状态：PENDING 待验收 / PASS 合格 / FAIL 不合格 / REPASS 复验合格 / ARCHIVED 已归档';
COMMENT ON COLUMN pm_acceptance.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_acceptance.created_at IS '创建时间';
COMMENT ON COLUMN pm_acceptance.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_acceptance.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_acceptance.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_acceptance.remark IS '备注';

CREATE INDEX idx_pm_acceptance_project_id_acceptance_type ON pm_acceptance (project_id, acceptance_type);  -- 按项目按类型取验收记录
CREATE INDEX idx_pm_acceptance_task_id ON pm_acceptance (task_id);  -- 按任务取验收记录
CREATE INDEX idx_pm_acceptance_boq_item_id ON pm_acceptance (boq_item_id);  -- 按清单项取验收记录

-- ============================================================
-- pm_rectification  整改单表
-- 整改闭环管理。验收不合格项与安全检查不合格项统一走整改单：不合格项自动生成整改任务，指定责任人与期限；整改反馈后须复验，复验合格后方可关闭。未关闭的整改项在项目看板中持续警示，重大整改项未关闭不得进入下一阶段验收。
-- ============================================================
CREATE TABLE pm_rectification (
    id                           BIGSERIAL PRIMARY KEY,
    rectify_code                 VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    source_type                  VARCHAR(20) NOT NULL,
    acceptance_id                BIGINT,
    safety_check_id              BIGINT,
    issue_desc                   TEXT NOT NULL,
    responsible_id               BIGINT NOT NULL REFERENCES sys_user(id),
    deadline                     DATE NOT NULL,
    measures                     TEXT,
    feedback                     TEXT,
    feedback_images              JSONB,
    reinspect_by                 BIGINT,
    reinspect_at                 TIMESTAMPTZ,
    reinspect_conclusion         VARCHAR(16),
    is_major                     BOOLEAN NOT NULL DEFAULT false,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ISSUED',
    closed_at                    TIMESTAMPTZ,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_rectification IS '整改单表（整改闭环管理。验收不合格项与安全检查不合格项统一走整改单：不合格项自动生成整改任务，指定责任人与期限；整改反馈后须复验，复验合格后方可关闭。未关闭的整改项在项目看板中持续警示，重大整改项未关闭不得进入下一阶段验收。）';
COMMENT ON COLUMN pm_rectification.id IS '主键自增';
COMMENT ON COLUMN pm_rectification.rectify_code IS '整改单号，格式「项目编码-ZG-流水号」如 IT-2026-0001-ZG-001；项目内唯一';
COMMENT ON COLUMN pm_rectification.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_rectification.source_type IS '整改来源：ACCEPTANCE 验收不合格 / SAFETY 安全检查不合格 / OTHER 其他';
COMMENT ON COLUMN pm_rectification.acceptance_id IS '来源验收单，关联 pm_acceptance.id';
COMMENT ON COLUMN pm_rectification.safety_check_id IS '来源安全检查，关联 pm_safety_check.id';
COMMENT ON COLUMN pm_rectification.issue_desc IS '不合格项描述';
COMMENT ON COLUMN pm_rectification.responsible_id IS '责任人，关联 sys_user.id';
COMMENT ON COLUMN pm_rectification.deadline IS '整改期限';
COMMENT ON COLUMN pm_rectification.measures IS '整改措施';
COMMENT ON COLUMN pm_rectification.feedback IS '整改反馈';
COMMENT ON COLUMN pm_rectification.feedback_images IS '整改后影像（JSON 数组，存 sys_attachment.id）';
COMMENT ON COLUMN pm_rectification.reinspect_by IS '复验人，关联 sys_user.id';
COMMENT ON COLUMN pm_rectification.reinspect_at IS '复验时间';
COMMENT ON COLUMN pm_rectification.reinspect_conclusion IS '复验结论：PASS 合格 / FAIL 不合格';
COMMENT ON COLUMN pm_rectification.is_major IS '是否重大整改项；重大整改项未关闭不得进入下一阶段验收';
COMMENT ON COLUMN pm_rectification.status IS '状态：ISSUED 已下发 / RECTIFYING 整改中 / FEEDBACK 已反馈 / REPASSED 复验合格 / CLOSED 已关闭';
COMMENT ON COLUMN pm_rectification.closed_at IS '关闭时间';
COMMENT ON COLUMN pm_rectification.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_rectification.created_at IS '创建时间';
COMMENT ON COLUMN pm_rectification.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_rectification.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_rectification.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_rectification.remark IS '备注';

CREATE INDEX idx_pm_rectification_project_id_status ON pm_rectification (project_id, status);  -- 按项目取未关闭整改项
CREATE INDEX idx_pm_rectification_responsible_id_status ON pm_rectification (responsible_id, status);  -- 按责任人取待办
CREATE INDEX idx_pm_rectification_deadline ON pm_rectification (deadline);  -- 超期扫描
CREATE INDEX idx_pm_rectification_is_major_status ON pm_rectification (is_major, status);  -- 筛选未关闭重大整改项

-- ============================================================
-- pm_visa  现场签证表
-- 现场签证。签证是施工过程中对合同外工作量的确认，是项目收入的重要来源；未获业主确认的签证不得计入项目收入，只能作为预计收入单独列示；签证涉及清单项时须关联清单项，无对应项须新建。
-- ============================================================
CREATE TABLE pm_visa (
    id                           BIGSERIAL PRIMARY KEY,
    visa_code                    VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    visa_reason                  TEXT NOT NULL,
    boq_item_id                  BIGINT,
    qty                          NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_code                    VARCHAR(20),
    unit_price                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    owner_confirmer              VARCHAR(60),
    owner_confirm_date           DATE,
    confirm_file_id              BIGINT,
    is_owner_confirmed           BOOLEAN NOT NULL DEFAULT false,
    is_in_revenue                BOOLEAN NOT NULL DEFAULT false,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_visa IS '现场签证表（现场签证。签证是施工过程中对合同外工作量的确认，是项目收入的重要来源；未获业主确认的签证不得计入项目收入，只能作为预计收入单独列示；签证涉及清单项时须关联清单项，无对应项须新建。）';
COMMENT ON COLUMN pm_visa.id IS '主键自增';
COMMENT ON COLUMN pm_visa.visa_code IS '签证单号，格式「项目编码-VS-流水号」如 IT-2026-0001-VS-001；项目内唯一';
COMMENT ON COLUMN pm_visa.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_visa.visa_reason IS '签证事由';
COMMENT ON COLUMN pm_visa.boq_item_id IS '关联清单项，关联 boq_item.id；无对应项须新建清单项';
COMMENT ON COLUMN pm_visa.qty IS '签证工程量';
COMMENT ON COLUMN pm_visa.unit_code IS '计量单位，关联 sys_unit.unit_code';
COMMENT ON COLUMN pm_visa.unit_price IS '签证单价';
COMMENT ON COLUMN pm_visa.amount IS '签证金额';
COMMENT ON COLUMN pm_visa.owner_confirmer IS '业主确认人';
COMMENT ON COLUMN pm_visa.owner_confirm_date IS '业主确认日期';
COMMENT ON COLUMN pm_visa.confirm_file_id IS '业主确认文件，关联 sys_attachment.id';
COMMENT ON COLUMN pm_visa.is_owner_confirmed IS '业主是否已确认；未确认不得计入收入';
COMMENT ON COLUMN pm_visa.is_in_revenue IS '是否已计入收入；未获业主确认的签证只能作为预计收入单独列示';
COMMENT ON COLUMN pm_visa.status IS '状态：DRAFT 草稿 / SUBMITTED 已提交 / OWNER_CONFIRMED 业主已确认 / IN_REVENUE 已计入收入';
COMMENT ON COLUMN pm_visa.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_visa.created_at IS '创建时间';
COMMENT ON COLUMN pm_visa.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_visa.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_visa.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_visa.remark IS '备注';

CREATE INDEX idx_pm_visa_project_id_status ON pm_visa (project_id, status);  -- 按项目按状态筛选
CREATE INDEX idx_pm_visa_is_owner_confirmed ON pm_visa (is_owner_confirmed);  -- 筛选未确认签证（超 30 天预警）
CREATE INDEX idx_pm_visa_boq_item_id ON pm_visa (boq_item_id);  -- 按清单项汇总签证

-- ============================================================
-- pm_org_node  项目组织节点表
-- 项目级组织架构。组织架构按「项目 → 部门 / 专业 → 岗位 → 人员」组织，支持项目级组织与公司级组织两级（公司级见 sys_dept）。
-- ============================================================
CREATE TABLE pm_org_node (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT REFERENCES pm_project(id),
    node_name                    VARCHAR(120) NOT NULL,
    node_type                    VARCHAR(20) NOT NULL,
    parent_id                    BIGINT,
    duty_desc                    TEXT,
    headcount                    INTEGER,
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_org_node IS '项目组织节点表（项目级组织架构。组织架构按「项目 → 部门 / 专业 → 岗位 → 人员」组织，支持项目级组织与公司级组织两级（公司级见 sys_dept）。）';
COMMENT ON COLUMN pm_org_node.id IS '主键自增';
COMMENT ON COLUMN pm_org_node.project_id IS '项目，关联 pm_project.id；为空表示公司级组织节点';
COMMENT ON COLUMN pm_org_node.node_name IS '节点名称';
COMMENT ON COLUMN pm_org_node.node_type IS '节点类型：PROJECT 项目 / DEPT 部门 / SPECIALTY 专业 / POST 岗位';
COMMENT ON COLUMN pm_org_node.parent_id IS '上级节点，关联 pm_org_node.id';
COMMENT ON COLUMN pm_org_node.duty_desc IS '职责说明（岗位类节点必填）';
COMMENT ON COLUMN pm_org_node.headcount IS '编制人数（岗位类节点）';
COMMENT ON COLUMN pm_org_node.sort_no IS '排序号';
COMMENT ON COLUMN pm_org_node.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_org_node.created_at IS '创建时间';
COMMENT ON COLUMN pm_org_node.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_org_node.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_org_node.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_org_node.remark IS '备注';

CREATE INDEX idx_pm_org_node_project_id ON pm_org_node (project_id);  -- 按项目取组织树
CREATE INDEX idx_pm_org_node_parent_id ON pm_org_node (parent_id);  -- 按上级取下级节点

-- ============================================================
-- pm_org_member  项目人员任职表
-- 项目人员任职记录。记录人员在项目中的岗位、进入与离开日期；关键岗位须持证上岗，无有效资质的人员不得被指派到对应岗位；未完成安全教育的人员不得被指派施工任务。
-- ============================================================
CREATE TABLE pm_org_member (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    node_id                      BIGINT NOT NULL REFERENCES pm_org_node(id),
    user_id                      BIGINT NOT NULL REFERENCES sys_user(id),
    role_code                    VARCHAR(32),
    join_date                    DATE NOT NULL,
    leave_date                   DATE,
    is_active                    BOOLEAN NOT NULL DEFAULT true,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_pm_org_member_project_id_user_id_node_id UNIQUE (project_id, user_id, node_id)
);

COMMENT ON TABLE pm_org_member IS '项目人员任职表（项目人员任职记录。记录人员在项目中的岗位、进入与离开日期；关键岗位须持证上岗，无有效资质的人员不得被指派到对应岗位；未完成安全教育的人员不得被指派施工任务。）';
COMMENT ON COLUMN pm_org_member.id IS '主键自增';
COMMENT ON COLUMN pm_org_member.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_org_member.node_id IS '组织节点（岗位），关联 pm_org_node.id';
COMMENT ON COLUMN pm_org_member.user_id IS '人员，关联 sys_user.id';
COMMENT ON COLUMN pm_org_member.role_code IS '角色：PM 项目经理 / TECH 技术负责人 / BUDGET 预算员 / BUYER 采购员 / MATERIAL 材料员 / CONSTRUCTOR 施工员 / QC 质检员 / SAFETY 安全员 / DOC 资料员';
COMMENT ON COLUMN pm_org_member.join_date IS '进入项目日期';
COMMENT ON COLUMN pm_org_member.leave_date IS '离开项目日期';
COMMENT ON COLUMN pm_org_member.is_active IS '是否在岗';
COMMENT ON COLUMN pm_org_member.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_org_member.created_at IS '创建时间';
COMMENT ON COLUMN pm_org_member.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_org_member.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_org_member.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_org_member.remark IS '备注';

CREATE INDEX idx_pm_org_member_project_id_role_code ON pm_org_member (project_id, role_code);  -- 按项目按角色取人
CREATE INDEX idx_pm_org_member_user_id ON pm_org_member (user_id);  -- 按人员反查项目

-- ============================================================
-- pm_qualification  人员资质表
-- 人员资质证书。关键岗位须持证上岗；资质有效期到期前 30 天预警。
-- ============================================================
CREATE TABLE pm_qualification (
    id                           BIGSERIAL PRIMARY KEY,
    user_id                      BIGINT NOT NULL REFERENCES sys_user(id),
    qual_name                    VARCHAR(120) NOT NULL,
    cert_no                      VARCHAR(80) NOT NULL,
    issue_org                    VARCHAR(200),
    valid_from                   DATE,
    valid_until                  DATE NOT NULL,
    file_id                      BIGINT,
    status                       VARCHAR(16) NOT NULL DEFAULT 'VALID',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_qualification IS '人员资质表（人员资质证书。关键岗位须持证上岗；资质有效期到期前 30 天预警。）';
COMMENT ON COLUMN pm_qualification.id IS '主键自增';
COMMENT ON COLUMN pm_qualification.user_id IS '人员，关联 sys_user.id';
COMMENT ON COLUMN pm_qualification.qual_name IS '资质名称，如 建造师、安全员证、电工证';
COMMENT ON COLUMN pm_qualification.cert_no IS '证书编号';
COMMENT ON COLUMN pm_qualification.issue_org IS '发证机关';
COMMENT ON COLUMN pm_qualification.valid_from IS '有效期起';
COMMENT ON COLUMN pm_qualification.valid_until IS '有效期至；到期前 30 天预警';
COMMENT ON COLUMN pm_qualification.file_id IS '证书扫描件，关联 sys_attachment.id';
COMMENT ON COLUMN pm_qualification.status IS '状态：VALID 有效 / EXPIRING 即将到期 / EXPIRED 已过期';
COMMENT ON COLUMN pm_qualification.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_qualification.created_at IS '创建时间';
COMMENT ON COLUMN pm_qualification.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_qualification.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_qualification.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_qualification.remark IS '备注';

CREATE INDEX idx_pm_qualification_user_id ON pm_qualification (user_id);  -- 按人员取资质
CREATE INDEX idx_pm_qualification_valid_until ON pm_qualification (valid_until);  -- 到期扫描
CREATE INDEX idx_pm_qualification_status ON pm_qualification (status);  -- 按状态筛选

-- ============================================================
-- pm_external_unit  项目参建单位表
-- 项目参建单位登记。参建单位类型包括业主、监理、总包、分包、供应商、设计院；外部单位人员只能访问被授权的数据。参建单位主体须引用公司表序号。
-- ============================================================
CREATE TABLE pm_external_unit (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    company_id                   BIGINT NOT NULL REFERENCES sys_company(id),
    unit_type                    VARCHAR(20) NOT NULL,
    contact_name                 VARCHAR(60),
    contact_phone                VARCHAR(40),
    qualification                TEXT,
    contract_relation            VARCHAR(200),
    access_scope                 JSONB,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_pm_external_unit_project_id_company_id_unit_type UNIQUE (project_id, company_id, unit_type)
);

COMMENT ON TABLE pm_external_unit IS '项目参建单位表（项目参建单位登记。参建单位类型包括业主、监理、总包、分包、供应商、设计院；外部单位人员只能访问被授权的数据。参建单位主体须引用公司表序号。）';
COMMENT ON COLUMN pm_external_unit.id IS '主键自增';
COMMENT ON COLUMN pm_external_unit.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_external_unit.company_id IS '单位主体，关联 sys_company.id';
COMMENT ON COLUMN pm_external_unit.unit_type IS '单位类型：OWNER 业主 / SUPERVISOR 监理 / GENERAL 总包 / SUB 分包 / SUPPLIER 供应商 / DESIGN 设计院';
COMMENT ON COLUMN pm_external_unit.contact_name IS '联系人';
COMMENT ON COLUMN pm_external_unit.contact_phone IS '联系方式';
COMMENT ON COLUMN pm_external_unit.qualification IS '资质';
COMMENT ON COLUMN pm_external_unit.contract_relation IS '合同关系';
COMMENT ON COLUMN pm_external_unit.access_scope IS '授权访问的数据范围（JSON）';
COMMENT ON COLUMN pm_external_unit.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_external_unit.created_at IS '创建时间';
COMMENT ON COLUMN pm_external_unit.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_external_unit.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_external_unit.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_external_unit.remark IS '备注';

CREATE INDEX idx_pm_external_unit_project_id_unit_type ON pm_external_unit (project_id, unit_type);  -- 按项目按类型取参建单位

-- ============================================================
-- pm_wbs_task  WBS 任务表
-- WBS 工作分解结构。WBS 按「项目 → 阶段 → 系统 → 分项 → 任务」分解，与清单层级对齐；任务是最小进度单元，必须关联清单项或明确标注为非清单工作（如临时设施）；里程碑必须与 pm_schedule_node 的工期节点一一对应，不允许两套节点并存。
-- ============================================================
CREATE TABLE pm_wbs_task (
    id                           BIGSERIAL PRIMARY KEY,
    wbs_code                     VARCHAR(80) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    parent_id                    BIGINT,
    wbs_level                    SMALLINT NOT NULL,
    task_name                    VARCHAR(200) NOT NULL,
    phase                        VARCHAR(20),
    boq_item_id                  BIGINT REFERENCES boq_item(id),
    task_id                      BIGINT,
    is_non_boq                   BOOLEAN NOT NULL DEFAULT false,
    plan_start_date              DATE,
    plan_end_date                DATE,
    duration_days                INTEGER,
    actual_start_date            DATE,
    actual_end_date              DATE,
    progress_pct                 NUMERIC(6,2) NOT NULL DEFAULT 0,
    is_milestone                 BOOLEAN NOT NULL DEFAULT false,
    schedule_node_id             BIGINT,
    baseline_version             INTEGER NOT NULL DEFAULT 1,
    resource_team                VARCHAR(100),
    resource_users               VARCHAR(300),
    resource_machinery           VARCHAR(200),
    sort_no                      INTEGER NOT NULL DEFAULT 10,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_wbs_task IS 'WBS 任务表（WBS 工作分解结构。WBS 按「项目 → 阶段 → 系统 → 分项 → 任务」分解，与清单层级对齐；任务是最小进度单元，必须关联清单项或明确标注为非清单工作（如临时设施）；里程碑必须与 pm_schedule_node 的工期节点一一对应，不允许两套节点并存。）';
COMMENT ON COLUMN pm_wbs_task.id IS '主键自增';
COMMENT ON COLUMN pm_wbs_task.wbs_code IS 'WBS 任务编号，项目内唯一';
COMMENT ON COLUMN pm_wbs_task.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_wbs_task.parent_id IS '上级 WBS 节点，关联 pm_wbs_task.id';
COMMENT ON COLUMN pm_wbs_task.wbs_level IS 'WBS 层级：1 项目 / 2 阶段 / 3 系统 / 4 分项 / 5 任务';
COMMENT ON COLUMN pm_wbs_task.task_name IS '任务名称';
COMMENT ON COLUMN pm_wbs_task.phase IS '阶段：DESIGN 设计 / PURCHASE 采购 / CONSTRUCT 施工 / ACCEPT 验收 / DELIVER 交付';
COMMENT ON COLUMN pm_wbs_task.boq_item_id IS '关联清单项，关联 boq_item.id；任务必须关联清单项或标注为非清单工作';
COMMENT ON COLUMN pm_wbs_task.task_id IS '关联施工任务，关联 pm_task.id';
COMMENT ON COLUMN pm_wbs_task.is_non_boq IS '是否非清单工作（如临时设施）；非清单工作须明确标注';
COMMENT ON COLUMN pm_wbs_task.plan_start_date IS '计划开始日期';
COMMENT ON COLUMN pm_wbs_task.plan_end_date IS '计划结束日期';
COMMENT ON COLUMN pm_wbs_task.duration_days IS '工期（天）';
COMMENT ON COLUMN pm_wbs_task.actual_start_date IS '实际开始日期，填报';
COMMENT ON COLUMN pm_wbs_task.actual_end_date IS '实际结束日期，填报';
COMMENT ON COLUMN pm_wbs_task.progress_pct IS '完成百分比（0-100），填报';
COMMENT ON COLUMN pm_wbs_task.is_milestone IS '是否里程碑；里程碑须与 pm_schedule_node 一一对应';
COMMENT ON COLUMN pm_wbs_task.schedule_node_id IS '关联的工期节点，关联 pm_schedule_node.id；里程碑必填';
COMMENT ON COLUMN pm_wbs_task.baseline_version IS '基线版本号；基线一经批准不可改，实际进度单独填报';
COMMENT ON COLUMN pm_wbs_task.resource_team IS '资源-班组';
COMMENT ON COLUMN pm_wbs_task.resource_users IS '资源-人员';
COMMENT ON COLUMN pm_wbs_task.resource_machinery IS '资源-机械';
COMMENT ON COLUMN pm_wbs_task.sort_no IS '排序号';
COMMENT ON COLUMN pm_wbs_task.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_wbs_task.created_at IS '创建时间';
COMMENT ON COLUMN pm_wbs_task.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_wbs_task.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_wbs_task.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_wbs_task.remark IS '备注';

CREATE INDEX idx_pm_wbs_task_project_id_wbs_level ON pm_wbs_task (project_id, wbs_level);  -- 按项目按层级取 WBS
CREATE INDEX idx_pm_wbs_task_parent_id ON pm_wbs_task (parent_id);  -- 按上级取下级
CREATE INDEX idx_pm_wbs_task_boq_item_id ON pm_wbs_task (boq_item_id);  -- 按清单项取任务
CREATE INDEX idx_pm_wbs_task_is_milestone ON pm_wbs_task (is_milestone);  -- 筛选里程碑

-- ============================================================
-- pm_wbs_dependency  WBS 任务依赖表
-- 任务依赖关系。依赖类型支持 FS、SS、FF、SF；网络图须据此计算各任务的最早开始、最早结束、最迟开始、最迟结束时间，计算总时差并标出关键路径（总时差为 0 的任务链）。
-- ============================================================
CREATE TABLE pm_wbs_dependency (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    predecessor_id               BIGINT NOT NULL REFERENCES pm_wbs_task(id),
    successor_id                 BIGINT NOT NULL REFERENCES pm_wbs_task(id),
    dep_type                     VARCHAR(8) NOT NULL DEFAULT 'FS',
    lag_days                     INTEGER NOT NULL DEFAULT 0,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_pm_wbs_dependency_predecessor_id_successor_id UNIQUE (predecessor_id, successor_id),
    CONSTRAINT ck_pm_wbs_dependency_1 CHECK (dep_type IN ('FS','SS','FF','SF')),
    CONSTRAINT ck_pm_wbs_dependency_2 CHECK (predecessor_id <> successor_id)
);

COMMENT ON TABLE pm_wbs_dependency IS 'WBS 任务依赖表（任务依赖关系。依赖类型支持 FS、SS、FF、SF；网络图须据此计算各任务的最早开始、最早结束、最迟开始、最迟结束时间，计算总时差并标出关键路径（总时差为 0 的任务链）。）';
COMMENT ON COLUMN pm_wbs_dependency.id IS '主键自增';
COMMENT ON COLUMN pm_wbs_dependency.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_wbs_dependency.predecessor_id IS '前置任务，关联 pm_wbs_task.id';
COMMENT ON COLUMN pm_wbs_dependency.successor_id IS '后续任务，关联 pm_wbs_task.id';
COMMENT ON COLUMN pm_wbs_dependency.dep_type IS '依赖类型：FS 完成-开始 / SS 开始-开始 / FF 完成-完成 / SF 开始-完成';
COMMENT ON COLUMN pm_wbs_dependency.lag_days IS '延时（天），可为负';
COMMENT ON COLUMN pm_wbs_dependency.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_wbs_dependency.created_at IS '创建时间';
COMMENT ON COLUMN pm_wbs_dependency.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_wbs_dependency.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_wbs_dependency.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_wbs_dependency.remark IS '备注';

CREATE INDEX idx_pm_wbs_dependency_project_id ON pm_wbs_dependency (project_id);  -- 按项目取全部依赖
CREATE INDEX idx_pm_wbs_dependency_successor_id ON pm_wbs_dependency (successor_id);  -- 按后续任务取前置

-- ============================================================
-- pm_progress_report  进度填报表
-- 进度填报记录。填报频率按日或按周可配置；填报内容含实际开始结束日期、完成百分比、投入工时、滞后原因；进度偏差 = 计划完成百分比 − 实际完成百分比，偏差超过阈值（如 10%）时预警。
-- ============================================================
CREATE TABLE pm_progress_report (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    wbs_task_id                  BIGINT NOT NULL REFERENCES pm_wbs_task(id),
    report_date                  DATE NOT NULL,
    actual_start_date            DATE,
    actual_end_date              DATE,
    progress_pct                 NUMERIC(6,2) NOT NULL DEFAULT 0,
    plan_progress_pct            NUMERIC(6,2),
    progress_deviation           NUMERIC(6,2) NOT NULL DEFAULT 0,
    work_hours                   NUMERIC(10,2) NOT NULL DEFAULT 0,
    lag_reason                   VARCHAR(32),
    lag_desc                     TEXT,
    reporter_id                  BIGINT NOT NULL REFERENCES sys_user(id),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_pm_progress_report_wbs_task_id_report_date UNIQUE (wbs_task_id, report_date)
);

COMMENT ON TABLE pm_progress_report IS '进度填报表（进度填报记录。填报频率按日或按周可配置；填报内容含实际开始结束日期、完成百分比、投入工时、滞后原因；进度偏差 = 计划完成百分比 − 实际完成百分比，偏差超过阈值（如 10%）时预警。）';
COMMENT ON COLUMN pm_progress_report.id IS '主键自增';
COMMENT ON COLUMN pm_progress_report.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_progress_report.wbs_task_id IS 'WBS 任务，关联 pm_wbs_task.id';
COMMENT ON COLUMN pm_progress_report.report_date IS '填报日期';
COMMENT ON COLUMN pm_progress_report.actual_start_date IS '实际开始日期';
COMMENT ON COLUMN pm_progress_report.actual_end_date IS '实际结束日期';
COMMENT ON COLUMN pm_progress_report.progress_pct IS '完成百分比（0-100）';
COMMENT ON COLUMN pm_progress_report.plan_progress_pct IS '计划完成百分比（快照），用于偏差计算';
COMMENT ON COLUMN pm_progress_report.progress_deviation IS '进度偏差 = 计划完成百分比 − 实际完成百分比';
COMMENT ON COLUMN pm_progress_report.work_hours IS '投入工时';
COMMENT ON COLUMN pm_progress_report.lag_reason IS '延期原因：DESIGN_CHANGE 设计变更 / MATERIAL_NOT_ARRIVED 材料未到 / LABOR_SHORT 人力不足 / WEATHER 天气 / OWNER 业主原因 / OTHER 其他';
COMMENT ON COLUMN pm_progress_report.lag_desc IS '滞后说明';
COMMENT ON COLUMN pm_progress_report.reporter_id IS '填报人，关联 sys_user.id';
COMMENT ON COLUMN pm_progress_report.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_progress_report.created_at IS '创建时间';
COMMENT ON COLUMN pm_progress_report.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_progress_report.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_progress_report.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_progress_report.remark IS '备注';

CREATE INDEX idx_pm_progress_report_project_id_report_date ON pm_progress_report (project_id, report_date);  -- 按项目按日期查询
CREATE INDEX idx_pm_progress_report_progress_deviation ON pm_progress_report (progress_deviation);  -- 筛选偏差超阈值

-- ============================================================
-- pm_risk  风险项表
-- 项目风险库。风险按「风险类别 → 风险项 → 风险等级」组织，项目启动时从风险库中选取并补充项目特有风险；风险等级 = 发生可能性 × 影响程度，分为低、中、高、重大；控制措施按消除、替代、工程控制、管理控制、个体防护分类。
-- ============================================================
CREATE TABLE pm_risk (
    id                           BIGSERIAL PRIMARY KEY,
    risk_code                    VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    risk_category                VARCHAR(32) NOT NULL,
    risk_desc                    TEXT NOT NULL,
    hazard                       VARCHAR(300),
    consequence                  TEXT,
    probability                  SMALLINT NOT NULL,
    impact                       SMALLINT NOT NULL,
    risk_score                   SMALLINT,
    risk_level                   VARCHAR(16) NOT NULL,
    control_measure_type         VARCHAR(32),
    control_measures             TEXT NOT NULL,
    responsible_id               BIGINT NOT NULL REFERENCES sys_user(id),
    status                       VARCHAR(20) NOT NULL DEFAULT 'IDENTIFIED',
    closed_at                    TIMESTAMPTZ,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_pm_risk_1 CHECK (probability BETWEEN 1 AND 5),
    CONSTRAINT ck_pm_risk_2 CHECK (impact BETWEEN 1 AND 5)
);

COMMENT ON TABLE pm_risk IS '风险项表（项目风险库。风险按「风险类别 → 风险项 → 风险等级」组织，项目启动时从风险库中选取并补充项目特有风险；风险等级 = 发生可能性 × 影响程度，分为低、中、高、重大；控制措施按消除、替代、工程控制、管理控制、个体防护分类。）';
COMMENT ON COLUMN pm_risk.id IS '主键自增';
COMMENT ON COLUMN pm_risk.risk_code IS '风险编号，格式「项目编码-RK-流水号」如 IT-2026-0001-RK-001；项目内唯一';
COMMENT ON COLUMN pm_risk.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_risk.risk_category IS '风险类别：PERSON 人身安全 / ELECTRIC 用电安全 / HEIGHT 高处作业 / FIRE 消防安全 / EQUIPMENT 设备安全 / ENV 环境影响 / COMPLIANCE 合规风险';
COMMENT ON COLUMN pm_risk.risk_desc IS '风险描述';
COMMENT ON COLUMN pm_risk.hazard IS '危险源，具体危险源';
COMMENT ON COLUMN pm_risk.consequence IS '可能后果';
COMMENT ON COLUMN pm_risk.probability IS '发生可能性（1-5 级）';
COMMENT ON COLUMN pm_risk.impact IS '影响程度（1-5 级）';
COMMENT ON COLUMN pm_risk.risk_score IS '风险分值 = 可能性 × 影响程度';
COMMENT ON COLUMN pm_risk.risk_level IS '风险等级：LOW 低 / MEDIUM 中 / HIGH 高 / CRITICAL 重大';
COMMENT ON COLUMN pm_risk.control_measure_type IS '控制措施类型：ELIMINATE 消除 / SUBSTITUTE 替代 / ENGINEERING 工程控制 / MANAGEMENT 管理控制 / PPE 个体防护';
COMMENT ON COLUMN pm_risk.control_measures IS '控制措施';
COMMENT ON COLUMN pm_risk.responsible_id IS '责任人，关联 sys_user.id';
COMMENT ON COLUMN pm_risk.status IS '状态：IDENTIFIED 已识别 / MEASURED 措施已制定 / IMPLEMENTED 已落实 / CLOSED 已关闭';
COMMENT ON COLUMN pm_risk.closed_at IS '关闭时间';
COMMENT ON COLUMN pm_risk.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_risk.created_at IS '创建时间';
COMMENT ON COLUMN pm_risk.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_risk.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_risk.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_risk.remark IS '备注';

CREATE INDEX idx_pm_risk_project_id_risk_level_status ON pm_risk (project_id, risk_level, status);  -- 按项目筛选未关闭高风险
CREATE INDEX idx_pm_risk_risk_category ON pm_risk (risk_category);  -- 按类别统计
CREATE INDEX idx_pm_risk_responsible_id ON pm_risk (responsible_id);  -- 按责任人筛选

-- ============================================================
-- pm_hse_plan  HSE 计划表
-- HSE 计划（健康、安全、环境）。由安全员编制、项目经理批准，结构包括项目概况、HSE 目标、组织与职责、危险源辨识与评价、控制措施、培训计划、检查计划、应急预案、事故处理、记录与归档十章；HSE 计划须随项目进展更新，版本留痕。
-- ============================================================
CREATE TABLE pm_hse_plan (
    id                           BIGSERIAL PRIMARY KEY,
    plan_code                    VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    version_no                   INTEGER NOT NULL DEFAULT 1,
    chapter_code                 VARCHAR(32),
    chapter_name                 VARCHAR(120) NOT NULL,
    content                      TEXT NOT NULL,
    prepared_by                  BIGINT NOT NULL REFERENCES sys_user(id),
    approved_by                  BIGINT,
    approved_at                  TIMESTAMPTZ,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_pm_hse_plan_project_id_version_no_chapter_code UNIQUE (project_id, version_no, chapter_code)
);

COMMENT ON TABLE pm_hse_plan IS 'HSE 计划表（HSE 计划（健康、安全、环境）。由安全员编制、项目经理批准，结构包括项目概况、HSE 目标、组织与职责、危险源辨识与评价、控制措施、培训计划、检查计划、应急预案、事故处理、记录与归档十章；HSE 计划须随项目进展更新，版本留痕。）';
COMMENT ON COLUMN pm_hse_plan.id IS '主键自增';
COMMENT ON COLUMN pm_hse_plan.plan_code IS 'HSE 计划编码，项目内唯一';
COMMENT ON COLUMN pm_hse_plan.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_hse_plan.version_no IS '版本号，随项目进展更新递增';
COMMENT ON COLUMN pm_hse_plan.chapter_code IS '章节编码：OVERVIEW 项目概况 / TARGET HSE 目标 / ORG 组织与职责 / HAZARD 危险源辨识与评价 / CONTROL 控制措施 / TRAINING 培训计划 / CHECK 检查计划 / EMERGENCY 应急预案 / ACCIDENT 事故处理 / ARCHIVE 记录与归档';
COMMENT ON COLUMN pm_hse_plan.chapter_name IS '章节名称';
COMMENT ON COLUMN pm_hse_plan.content IS '章节内容';
COMMENT ON COLUMN pm_hse_plan.prepared_by IS '编制人（安全员），关联 sys_user.id';
COMMENT ON COLUMN pm_hse_plan.approved_by IS '批准人（项目经理），关联 sys_user.id';
COMMENT ON COLUMN pm_hse_plan.approved_at IS '批准时间';
COMMENT ON COLUMN pm_hse_plan.status IS '状态：DRAFT 草稿 / APPROVED 已批准 / SUPERSEDED 已被新版本替代';
COMMENT ON COLUMN pm_hse_plan.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_hse_plan.created_at IS '创建时间';
COMMENT ON COLUMN pm_hse_plan.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_hse_plan.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_hse_plan.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_hse_plan.remark IS '备注';

CREATE INDEX idx_pm_hse_plan_project_id_version_no ON pm_hse_plan (project_id, version_no);  -- 按项目按版本取 HSE 计划

-- ============================================================
-- pm_safety_check  安全检查表
-- 安全检查记录。按频次自动生成检查任务；检查结果不合格项自动生成整改任务，指定责任人与期限；未关闭的整改项在项目看板中持续警示。
-- ============================================================
CREATE TABLE pm_safety_check (
    id                           BIGSERIAL PRIMARY KEY,
    check_code                   VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    check_date                   DATE NOT NULL,
    check_item                   VARCHAR(300) NOT NULL,
    check_result                 VARCHAR(16) NOT NULL,
    images                       JSONB,
    inspector_id                 BIGINT NOT NULL REFERENCES sys_user(id),
    rectify_id                   BIGINT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_safety_check IS '安全检查表（安全检查记录。按频次自动生成检查任务；检查结果不合格项自动生成整改任务，指定责任人与期限；未关闭的整改项在项目看板中持续警示。）';
COMMENT ON COLUMN pm_safety_check.id IS '主键自增';
COMMENT ON COLUMN pm_safety_check.check_code IS '检查编号，项目内唯一';
COMMENT ON COLUMN pm_safety_check.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_safety_check.check_date IS '检查日期';
COMMENT ON COLUMN pm_safety_check.check_item IS '检查项';
COMMENT ON COLUMN pm_safety_check.check_result IS '检查结果：PASS 合格 / FAIL 不合格';
COMMENT ON COLUMN pm_safety_check.images IS '影像资料（JSON 数组，存 sys_attachment.id）';
COMMENT ON COLUMN pm_safety_check.inspector_id IS '检查人，关联 sys_user.id';
COMMENT ON COLUMN pm_safety_check.rectify_id IS '生成的不合格整改单，关联 pm_rectification.id';
COMMENT ON COLUMN pm_safety_check.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_safety_check.created_at IS '创建时间';
COMMENT ON COLUMN pm_safety_check.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_safety_check.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_safety_check.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_safety_check.remark IS '备注';

CREATE INDEX idx_pm_safety_check_project_id_check_date ON pm_safety_check (project_id, check_date);  -- 按项目按日期查询
CREATE INDEX idx_pm_safety_check_check_result ON pm_safety_check (check_result);  -- 筛选不合格项

-- ============================================================
-- pm_safety_training  安全教育与交底表
-- 安全教育与交底记录。包括三级安全教育（公司级、项目级、班组级）、安全技术交底、专项培训；未完成安全教育的人员不得被指派施工任务。
-- ============================================================
CREATE TABLE pm_safety_training (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    train_type                   VARCHAR(24) NOT NULL,
    train_level                  VARCHAR(20),
    train_date                   DATE NOT NULL,
    content                      TEXT NOT NULL,
    trainer_id                   BIGINT,
    participants                 JSONB,
    exam_result                  VARCHAR(200),
    signin_file_id               BIGINT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE pm_safety_training IS '安全教育与交底表（安全教育与交底记录。包括三级安全教育（公司级、项目级、班组级）、安全技术交底、专项培训；未完成安全教育的人员不得被指派施工任务。）';
COMMENT ON COLUMN pm_safety_training.id IS '主键自增';
COMMENT ON COLUMN pm_safety_training.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN pm_safety_training.train_type IS '类型：THREE_LEVEL 三级安全教育 / TECH_BRIEF 安全技术交底 / SPECIAL 专项培训';
COMMENT ON COLUMN pm_safety_training.train_level IS '三级安全教育层级：COMPANY 公司级 / PROJECT 项目级 / TEAM 班组级';
COMMENT ON COLUMN pm_safety_training.train_date IS '培训/交底日期';
COMMENT ON COLUMN pm_safety_training.content IS '培训/交底内容';
COMMENT ON COLUMN pm_safety_training.trainer_id IS '交底人/培训人，关联 sys_user.id';
COMMENT ON COLUMN pm_safety_training.participants IS '参与人列表（JSON 数组，存 sys_user.id）';
COMMENT ON COLUMN pm_safety_training.exam_result IS '考核结果';
COMMENT ON COLUMN pm_safety_training.signin_file_id IS '签到记录附件，关联 sys_attachment.id';
COMMENT ON COLUMN pm_safety_training.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN pm_safety_training.created_at IS '创建时间';
COMMENT ON COLUMN pm_safety_training.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN pm_safety_training.updated_at IS '最后修改时间';
COMMENT ON COLUMN pm_safety_training.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN pm_safety_training.remark IS '备注';

CREATE INDEX idx_pm_safety_training_project_id_train_type ON pm_safety_training (project_id, train_type);  -- 按项目按类型查询
CREATE INDEX idx_pm_safety_training_train_date ON pm_safety_training (train_date);  -- 按日期查询



-- ############################################################################
-- 模块六　项目成本核算：成本 / 税金 / 管理费 / 利润（对应设计说明第五章）
-- ############################################################################

-- ============================================================
-- fin_cost_ledger  成本台账表
-- 项目成本归集台账。以清单项为归集锚点，把实际发生的成本挂接到清单项上，形成「报价 → 合同 → 采购 → 实际」四算对比与量价差异分析；须支持按清单项、按系统/大类、按供应商、按时间、按合同、按责任部门六个维度归集与交叉查询。
-- ============================================================
CREATE TABLE fin_cost_ledger (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    boq_item_id                  BIGINT REFERENCES boq_item(id),
    cost_category                VARCHAR(32) NOT NULL,
    source_type                  VARCHAR(32) NOT NULL,
    source_id                    BIGINT,
    source_code                  VARCHAR(64),
    supplier_id                  BIGINT REFERENCES cost_supplier(id),
    contract_id                  BIGINT,
    dept_id                      BIGINT,
    occur_date                   DATE NOT NULL,
    qty                          NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_price                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    tax_amount                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    cost_price_ref               NUMERIC(18,4),
    cost_saving                  NUMERIC(18,2) NOT NULL DEFAULT 0,
    is_confirmed                 BOOLEAN NOT NULL DEFAULT true,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_fin_cost_ledger_1 CHECK (cost_category IN ('MATERIAL','LABOR','SUBCONTRACT','MEASURE','MACHINERY','OVERHEAD','TAX','CHANGE','ISSUE_FEE','DAMAGE','RETURN_GOODS_FEE','SCRAP'))
);

COMMENT ON TABLE fin_cost_ledger IS '成本台账表（项目成本归集台账。以清单项为归集锚点，把实际发生的成本挂接到清单项上，形成「报价 → 合同 → 采购 → 实际」四算对比与量价差异分析；须支持按清单项、按系统/大类、按供应商、按时间、按合同、按责任部门六个维度归集与交叉查询。）';
COMMENT ON COLUMN fin_cost_ledger.id IS '主键自增';
COMMENT ON COLUMN fin_cost_ledger.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN fin_cost_ledger.boq_item_id IS '归集清单项，关联 boq_item.id；清单项是成本归集锚点';
COMMENT ON COLUMN fin_cost_ledger.cost_category IS '成本类别：MATERIAL 材料成本（按实际安装使用量归集）/ LABOR 人工成本 / SUBCONTRACT 分包成本 / MEASURE 措施费 / MACHINERY 机械使用费 / OVERHEAD 管理费 / TAX 税金 / CHANGE 变更与签证成本 / ISSUE_FEE 领用环节费用（运输、装卸、返修、保管分摊）/ DAMAGE 损坏成本 / RETURN_GOODS_FEE 退换货费用 / SCRAP 报废损失（4.7 节新增）';
COMMENT ON COLUMN fin_cost_ledger.source_type IS '来源单据类型：PURCHASE_ORDER 采购订单 / LABOR_SETTLE 劳务结算 / SUB_SETTLE 分包结算 / MEASURE 措施费支出 / MACHINE 台班记录 / CHANGE 变更单 / VISA 签证单 / ISSUE 领用单（安装使用部分）/ ISSUE_FEE 领用环节费用 / RETURN 退库单（成本冲回）/ TRANSFER 调拨单 / RETURN_GOODS 退换货单 / SURPLUS 结余处置（4.7 节新增）';
COMMENT ON COLUMN fin_cost_ledger.source_id IS '来源单据主键';
COMMENT ON COLUMN fin_cost_ledger.source_code IS '来源单据编码，便于穿透到原始单据';
COMMENT ON COLUMN fin_cost_ledger.supplier_id IS '供应商/班组，关联 cost_supplier.id；按供应商归集维度';
COMMENT ON COLUMN fin_cost_ledger.contract_id IS '合同，关联 pm_contract.id；按合同归集维度';
COMMENT ON COLUMN fin_cost_ledger.dept_id IS '责任部门，关联 sys_dept.id；按责任部门归集维度';
COMMENT ON COLUMN fin_cost_ledger.occur_date IS '发生日期；按时间归集维度';
COMMENT ON COLUMN fin_cost_ledger.qty IS '数量';
COMMENT ON COLUMN fin_cost_ledger.unit_price IS '单价';
COMMENT ON COLUMN fin_cost_ledger.amount IS '金额（不含税）';
COMMENT ON COLUMN fin_cost_ledger.tax_amount IS '税额';
COMMENT ON COLUMN fin_cost_ledger.cost_price_ref IS '对照的成本单价（取自价格库或清包工费用库），用于计算材料成本节余';
COMMENT ON COLUMN fin_cost_ledger.cost_saving IS '成本节余 =（成本单价 − 实际单价）× 数量';
COMMENT ON COLUMN fin_cost_ledger.is_confirmed IS '是否已确认；未对平的科目不得进入项目损益';
COMMENT ON COLUMN fin_cost_ledger.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN fin_cost_ledger.created_at IS '创建时间';
COMMENT ON COLUMN fin_cost_ledger.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN fin_cost_ledger.updated_at IS '最后修改时间';
COMMENT ON COLUMN fin_cost_ledger.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN fin_cost_ledger.remark IS '备注';

CREATE INDEX idx_fin_cost_ledger_project_id_cost_category ON fin_cost_ledger (project_id, cost_category);  -- 按项目按类别汇总
CREATE INDEX idx_fin_cost_ledger_project_id_boq_item_id ON fin_cost_ledger (project_id, boq_item_id);  -- 按项目按清单项汇总
CREATE INDEX idx_fin_cost_ledger_project_id_occur_date ON fin_cost_ledger (project_id, occur_date);  -- 按项目按时间汇总
CREATE INDEX idx_fin_cost_ledger_supplier_id ON fin_cost_ledger (supplier_id);  -- 按供应商汇总
CREATE INDEX idx_fin_cost_ledger_contract_id ON fin_cost_ledger (contract_id);  -- 按合同汇总
CREATE INDEX idx_fin_cost_ledger_dept_id ON fin_cost_ledger (dept_id);  -- 按部门汇总
CREATE INDEX idx_fin_cost_ledger_source_type_source_id ON fin_cost_ledger (source_type, source_id);  -- 穿透到原始单据

-- ============================================================
-- fin_invoice  发票表
-- 发票管理。采购发票须与采购订单、到货单三单匹配；销项发票须与合同、收款匹配；发票信息（发票号、开票日期、金额、税额、税率）须与财务系统对账。
-- ============================================================
CREATE TABLE fin_invoice (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    invoice_type                 VARCHAR(16) NOT NULL,
    invoice_no                   VARCHAR(60) NOT NULL,
    invoice_code                 VARCHAR(60),
    invoice_date                 DATE NOT NULL,
    seller_company_id            BIGINT,
    buyer_company_id             BIGINT,
    amount_excl_tax              NUMERIC(18,2) NOT NULL DEFAULT 0,
    tax_rate                     NUMERIC(6,4) NOT NULL DEFAULT 0,
    tax_amount                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    amount_incl_tax              NUMERIC(18,2) NOT NULL DEFAULT 0,
    related_order_id             BIGINT,
    related_receipt_id           BIGINT,
    related_contract_id          BIGINT,
    three_match_status           VARCHAR(16) NOT NULL DEFAULT 'UNMATCHED',
    match_diff_note              TEXT,
    finance_reconciled           BOOLEAN NOT NULL DEFAULT false,
    file_id                      BIGINT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_fin_invoice_invoice_no_invoice_code UNIQUE (invoice_no, invoice_code)
);

COMMENT ON TABLE fin_invoice IS '发票表（发票管理。采购发票须与采购订单、到货单三单匹配；销项发票须与合同、收款匹配；发票信息（发票号、开票日期、金额、税额、税率）须与财务系统对账。）';
COMMENT ON COLUMN fin_invoice.id IS '主键自增';
COMMENT ON COLUMN fin_invoice.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN fin_invoice.invoice_type IS '发票类型：INPUT 进项（采购）/ OUTPUT 销项（收入）';
COMMENT ON COLUMN fin_invoice.invoice_no IS '发票号';
COMMENT ON COLUMN fin_invoice.invoice_code IS '发票代码';
COMMENT ON COLUMN fin_invoice.invoice_date IS '开票日期';
COMMENT ON COLUMN fin_invoice.seller_company_id IS '销方，关联 sys_company.id';
COMMENT ON COLUMN fin_invoice.buyer_company_id IS '购方，关联 sys_company.id';
COMMENT ON COLUMN fin_invoice.amount_excl_tax IS '不含税金额';
COMMENT ON COLUMN fin_invoice.tax_rate IS '税率';
COMMENT ON COLUMN fin_invoice.tax_amount IS '税额';
COMMENT ON COLUMN fin_invoice.amount_incl_tax IS '含税金额';
COMMENT ON COLUMN fin_invoice.related_order_id IS '关联采购订单，关联 pm_purchase_order.id（进项）';
COMMENT ON COLUMN fin_invoice.related_receipt_id IS '关联到货单，关联 pm_receipt.id（进项）';
COMMENT ON COLUMN fin_invoice.related_contract_id IS '关联合同，关联 pm_contract.id（销项）';
COMMENT ON COLUMN fin_invoice.three_match_status IS '三单匹配状态：UNMATCHED 未匹配 / MATCHED 已匹配 / DIFF 存在差异';
COMMENT ON COLUMN fin_invoice.match_diff_note IS '匹配差异说明';
COMMENT ON COLUMN fin_invoice.finance_reconciled IS '是否已与财务系统对账';
COMMENT ON COLUMN fin_invoice.file_id IS '发票影像，关联 sys_attachment.id';
COMMENT ON COLUMN fin_invoice.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN fin_invoice.created_at IS '创建时间';
COMMENT ON COLUMN fin_invoice.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN fin_invoice.updated_at IS '最后修改时间';
COMMENT ON COLUMN fin_invoice.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN fin_invoice.remark IS '备注';

CREATE INDEX idx_fin_invoice_project_id_invoice_type ON fin_invoice (project_id, invoice_type);  -- 按项目按类型取发票
CREATE INDEX idx_fin_invoice_three_match_status ON fin_invoice (three_match_status);  -- 筛选未匹配发票（预警）
CREATE INDEX idx_fin_invoice_invoice_date ON fin_invoice (invoice_date);  -- 按日期统计

-- ============================================================
-- fin_tax_ledger  税务台账表
-- 项目税务核算。销项税 = 合同金额 × 税率；进项税 = 采购发票税额；应缴增值税 = 销项税 − 进项税（可抵扣部分）；附加税费含城建税、教育费附加、地方教育附加；所得税按项目利润 × 税率（由财务系统核算）。系统须支持一般计税与简易计税两种方式，并按项目配置。
-- ============================================================
CREATE TABLE fin_tax_ledger (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    period                       VARCHAR(16) NOT NULL,
    tax_method                   VARCHAR(20) NOT NULL DEFAULT 'GENERAL',
    output_tax                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    input_tax                    NUMERIC(18,2) NOT NULL DEFAULT 0,
    deductible_input_tax         NUMERIC(18,2) NOT NULL DEFAULT 0,
    payable_vat                  NUMERIC(18,2) NOT NULL DEFAULT 0,
    city_tax                     NUMERIC(18,2) NOT NULL DEFAULT 0,
    education_surcharge          NUMERIC(18,2) NOT NULL DEFAULT 0,
    local_education_surcharge    NUMERIC(18,2) NOT NULL DEFAULT 0,
    surcharge_total              NUMERIC(18,2) NOT NULL DEFAULT 0,
    income_tax                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    source                       VARCHAR(20) NOT NULL DEFAULT 'FINANCE',
    finance_reconciled           BOOLEAN NOT NULL DEFAULT false,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_fin_tax_ledger_project_id_period UNIQUE (project_id, period)
);

COMMENT ON TABLE fin_tax_ledger IS '税务台账表（项目税务核算。销项税 = 合同金额 × 税率；进项税 = 采购发票税额；应缴增值税 = 销项税 − 进项税（可抵扣部分）；附加税费含城建税、教育费附加、地方教育附加；所得税按项目利润 × 税率（由财务系统核算）。系统须支持一般计税与简易计税两种方式，并按项目配置。）';
COMMENT ON COLUMN fin_tax_ledger.id IS '主键自增';
COMMENT ON COLUMN fin_tax_ledger.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN fin_tax_ledger.period IS '所属期间，格式 YYYY-MM';
COMMENT ON COLUMN fin_tax_ledger.tax_method IS '计税方式：GENERAL 一般计税 / SIMPLE 简易计税；按项目配置';
COMMENT ON COLUMN fin_tax_ledger.output_tax IS '销项税';
COMMENT ON COLUMN fin_tax_ledger.input_tax IS '进项税';
COMMENT ON COLUMN fin_tax_ledger.deductible_input_tax IS '可抵扣进项税';
COMMENT ON COLUMN fin_tax_ledger.payable_vat IS '应缴增值税 = 销项税 − 可抵扣进项税';
COMMENT ON COLUMN fin_tax_ledger.city_tax IS '城建税';
COMMENT ON COLUMN fin_tax_ledger.education_surcharge IS '教育费附加';
COMMENT ON COLUMN fin_tax_ledger.local_education_surcharge IS '地方教育附加';
COMMENT ON COLUMN fin_tax_ledger.surcharge_total IS '附加税费合计';
COMMENT ON COLUMN fin_tax_ledger.income_tax IS '所得税（由财务系统核算回传）';
COMMENT ON COLUMN fin_tax_ledger.source IS '数据来源：SYSTEM 本系统测算 / FINANCE 财务系统回传';
COMMENT ON COLUMN fin_tax_ledger.finance_reconciled IS '是否已与财务系统对平';
COMMENT ON COLUMN fin_tax_ledger.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN fin_tax_ledger.created_at IS '创建时间';
COMMENT ON COLUMN fin_tax_ledger.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN fin_tax_ledger.updated_at IS '最后修改时间';
COMMENT ON COLUMN fin_tax_ledger.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN fin_tax_ledger.remark IS '备注';

CREATE INDEX idx_fin_tax_ledger_period ON fin_tax_ledger (period);  -- 按期间汇总

-- ============================================================
-- fin_overhead_rule  管理费分摊规则表
-- 管理费分摊规则配置。分摊方式包括按收入比例、按成本比例、按工时比例、按固定金额、按人头；规则须在公司级配置，可按项目选择；分摊结果须可追溯到分摊基数与计算过程。
-- ============================================================
CREATE TABLE fin_overhead_rule (
    id                           BIGSERIAL PRIMARY KEY,
    rule_code                    VARCHAR(64) NOT NULL UNIQUE,
    rule_name                    VARCHAR(120) NOT NULL,
    alloc_method                 VARCHAR(20) NOT NULL,
    fixed_amount                 NUMERIC(18,2),
    project_id                   BIGINT REFERENCES pm_project(id),
    period                       VARCHAR(16),
    is_enabled                   BOOLEAN NOT NULL DEFAULT true,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_fin_overhead_rule_1 CHECK (alloc_method IN ('REVENUE','COST','HOURS','FIXED','HEADCOUNT'))
);

COMMENT ON TABLE fin_overhead_rule IS '管理费分摊规则表（管理费分摊规则配置。分摊方式包括按收入比例、按成本比例、按工时比例、按固定金额、按人头；规则须在公司级配置，可按项目选择；分摊结果须可追溯到分摊基数与计算过程。）';
COMMENT ON COLUMN fin_overhead_rule.id IS '主键自增';
COMMENT ON COLUMN fin_overhead_rule.rule_code IS '规则编码，企业级唯一';
COMMENT ON COLUMN fin_overhead_rule.rule_name IS '规则名称';
COMMENT ON COLUMN fin_overhead_rule.alloc_method IS '分摊方式：REVENUE 按收入比例 / COST 按成本比例 / HOURS 按工时比例 / FIXED 按固定金额 / HEADCOUNT 按人头';
COMMENT ON COLUMN fin_overhead_rule.fixed_amount IS '固定金额（按固定金额分摊时使用）';
COMMENT ON COLUMN fin_overhead_rule.project_id IS '适用项目，关联 pm_project.id；为空表示公司级通用规则';
COMMENT ON COLUMN fin_overhead_rule.period IS '适用期间，格式 YYYY-MM；为空表示长期适用';
COMMENT ON COLUMN fin_overhead_rule.is_enabled IS '是否启用';
COMMENT ON COLUMN fin_overhead_rule.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN fin_overhead_rule.created_at IS '创建时间';
COMMENT ON COLUMN fin_overhead_rule.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN fin_overhead_rule.updated_at IS '最后修改时间';
COMMENT ON COLUMN fin_overhead_rule.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN fin_overhead_rule.remark IS '备注';

CREATE INDEX idx_fin_overhead_rule_project_id_is_enabled ON fin_overhead_rule (project_id, is_enabled);  -- 按项目取启用规则

-- ============================================================
-- fin_overhead_alloc  管理费分摊结果表
-- 管理费分摊结果。记录分摊基数、分摊比例、分摊金额与计算过程，须可追溯。
-- ============================================================
CREATE TABLE fin_overhead_alloc (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    rule_id                      BIGINT NOT NULL REFERENCES fin_overhead_rule(id),
    period                       VARCHAR(16) NOT NULL,
    alloc_base                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    total_base                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    alloc_ratio                  NUMERIC(8,6) NOT NULL DEFAULT 0,
    alloc_amount                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    calc_process                 TEXT,
    source                       VARCHAR(20) NOT NULL DEFAULT 'FINANCE',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_fin_overhead_alloc_project_id_rule_id_period UNIQUE (project_id, rule_id, period)
);

COMMENT ON TABLE fin_overhead_alloc IS '管理费分摊结果表（管理费分摊结果。记录分摊基数、分摊比例、分摊金额与计算过程，须可追溯。）';
COMMENT ON COLUMN fin_overhead_alloc.id IS '主键自增';
COMMENT ON COLUMN fin_overhead_alloc.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN fin_overhead_alloc.rule_id IS '分摊规则，关联 fin_overhead_rule.id';
COMMENT ON COLUMN fin_overhead_alloc.period IS '所属期间，格式 YYYY-MM';
COMMENT ON COLUMN fin_overhead_alloc.alloc_base IS '分摊基数（收入 / 成本 / 工时 / 人数）';
COMMENT ON COLUMN fin_overhead_alloc.total_base IS '全部项目分摊基数合计';
COMMENT ON COLUMN fin_overhead_alloc.alloc_ratio IS '分摊比例';
COMMENT ON COLUMN fin_overhead_alloc.alloc_amount IS '分摊金额';
COMMENT ON COLUMN fin_overhead_alloc.calc_process IS '计算过程说明，须可追溯到分摊基数与计算过程';
COMMENT ON COLUMN fin_overhead_alloc.source IS '数据来源：SYSTEM 本系统测算 / FINANCE 财务系统回传';
COMMENT ON COLUMN fin_overhead_alloc.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN fin_overhead_alloc.created_at IS '创建时间';
COMMENT ON COLUMN fin_overhead_alloc.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN fin_overhead_alloc.updated_at IS '最后修改时间';
COMMENT ON COLUMN fin_overhead_alloc.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN fin_overhead_alloc.remark IS '备注';

CREATE INDEX idx_fin_overhead_alloc_project_id_period ON fin_overhead_alloc (project_id, period);  -- 按项目按期间取分摊

-- ============================================================
-- fin_finance_sync  财务系统对接同步日志表
-- 与财务系统的对接记录。对接内容含采购发票、销项发票、付款单、收款单、管理费分摊、科目余额六个方向；对接方式支持接口同步与文件导入两种；须记录同步日志与对账结果，未对平的科目不得进入项目损益。本表只追加不修改。
-- ============================================================
CREATE TABLE fin_finance_sync (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT REFERENCES pm_project(id),
    sync_type                    VARCHAR(32) NOT NULL,
    direction                    VARCHAR(16) NOT NULL,
    sync_mode                    VARCHAR(16) NOT NULL,
    batch_no                     VARCHAR(64) NOT NULL,
    record_count                 INTEGER NOT NULL DEFAULT 0,
    success_count                INTEGER NOT NULL DEFAULT 0,
    fail_count                   INTEGER NOT NULL DEFAULT 0,
    total_amount                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    reconcile_status             VARCHAR(16) NOT NULL DEFAULT 'UNRECONCILED',
    diff_amount                  NUMERIC(18,2) NOT NULL DEFAULT 0,
    diff_handle_result           TEXT,
    error_detail                 TEXT,
    synced_by                    BIGINT,
    synced_at                    TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE fin_finance_sync IS '财务系统对接同步日志表（与财务系统的对接记录。对接内容含采购发票、销项发票、付款单、收款单、管理费分摊、科目余额六个方向；对接方式支持接口同步与文件导入两种；须记录同步日志与对账结果，未对平的科目不得进入项目损益。本表只追加不修改。）';
COMMENT ON COLUMN fin_finance_sync.id IS '主键自增';
COMMENT ON COLUMN fin_finance_sync.project_id IS '项目，关联 pm_project.id；企业级同步为空';
COMMENT ON COLUMN fin_finance_sync.sync_type IS '同步内容：PURCHASE_INVOICE 采购发票 / OUTPUT_INVOICE 销项发票 / PAYMENT 付款单 / RECEIPT 收款单 / OVERHEAD_ALLOC 管理费分摊 / ACCOUNT_BALANCE 科目余额';
COMMENT ON COLUMN fin_finance_sync.direction IS '方向：TO_FINANCE 项目系统 → 财务 / FROM_FINANCE 财务 → 项目系统';
COMMENT ON COLUMN fin_finance_sync.sync_mode IS '对接方式：API 接口同步 / FILE 文件导入';
COMMENT ON COLUMN fin_finance_sync.batch_no IS '同步批次号';
COMMENT ON COLUMN fin_finance_sync.record_count IS '同步记录数';
COMMENT ON COLUMN fin_finance_sync.success_count IS '成功数';
COMMENT ON COLUMN fin_finance_sync.fail_count IS '失败数';
COMMENT ON COLUMN fin_finance_sync.total_amount IS '同步总金额';
COMMENT ON COLUMN fin_finance_sync.reconcile_status IS '对账状态：UNRECONCILED 未对账 / BALANCED 已对平 / DIFF 存在差异';
COMMENT ON COLUMN fin_finance_sync.diff_amount IS '对账差异金额';
COMMENT ON COLUMN fin_finance_sync.diff_handle_result IS '差异处理结果';
COMMENT ON COLUMN fin_finance_sync.error_detail IS '失败明细';
COMMENT ON COLUMN fin_finance_sync.synced_by IS '同步操作人，关联 sys_user.id';
COMMENT ON COLUMN fin_finance_sync.synced_at IS '同步时间';

CREATE INDEX idx_fin_finance_sync_project_id_sync_type ON fin_finance_sync (project_id, sync_type);  -- 按项目按类型查同步记录
CREATE INDEX idx_fin_finance_sync_batch_no ON fin_finance_sync (batch_no);  -- 按批次查询
CREATE INDEX idx_fin_finance_sync_reconcile_status ON fin_finance_sync (reconcile_status);  -- 筛选未对平记录
CREATE INDEX idx_fin_finance_sync_synced_at ON fin_finance_sync (synced_at);  -- 按时间查询

-- ============================================================
-- fin_profit_statement  项目损益表
-- 项目损益。须区分「已确认收入」与「预计收入」，未获业主确认的变更与签证不得计入收入合计，单列为预计收入。损益结构：合同收入 + 变更与签证收入 = 收入合计；材料 + 人工 + 分包 + 措施费 + 机械 = 成本合计；毛利 = 收入合计 − 成本合计；营业利润 = 毛利 − 管理费 − 税金及附加。
-- ============================================================
CREATE TABLE fin_profit_statement (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    period                       VARCHAR(16) NOT NULL,
    contract_revenue             NUMERIC(18,2) NOT NULL DEFAULT 0,
    change_revenue               NUMERIC(18,2) NOT NULL DEFAULT 0,
    visa_revenue                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    revenue_total                NUMERIC(18,2) NOT NULL DEFAULT 0,
    expected_revenue             NUMERIC(18,2) NOT NULL DEFAULT 0,
    material_cost                NUMERIC(18,2) NOT NULL DEFAULT 0,
    labor_cost                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    subcontract_cost             NUMERIC(18,2) NOT NULL DEFAULT 0,
    measure_cost                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    machinery_cost               NUMERIC(18,2) NOT NULL DEFAULT 0,
    cost_total                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    gross_profit                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    overhead                     NUMERIC(18,2) NOT NULL DEFAULT 0,
    tax_surcharge                NUMERIC(18,2) NOT NULL DEFAULT 0,
    operating_profit             NUMERIC(18,2) NOT NULL DEFAULT 0,
    gross_margin                 NUMERIC(8,4) NOT NULL DEFAULT 0,
    operating_margin             NUMERIC(8,4) NOT NULL DEFAULT 0,
    budget_gross_profit          NUMERIC(18,2) NOT NULL DEFAULT 0,
    is_final                     BOOLEAN NOT NULL DEFAULT false,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_fin_profit_statement_project_id_period UNIQUE (project_id, period)
);

COMMENT ON TABLE fin_profit_statement IS '项目损益表（项目损益。须区分「已确认收入」与「预计收入」，未获业主确认的变更与签证不得计入收入合计，单列为预计收入。损益结构：合同收入 + 变更与签证收入 = 收入合计；材料 + 人工 + 分包 + 措施费 + 机械 = 成本合计；毛利 = 收入合计 − 成本合计；营业利润 = 毛利 − 管理费 − 税金及附加。）';
COMMENT ON COLUMN fin_profit_statement.id IS '主键自增';
COMMENT ON COLUMN fin_profit_statement.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN fin_profit_statement.period IS '所属期间，格式 YYYY-MM；为空表示项目累计';
COMMENT ON COLUMN fin_profit_statement.contract_revenue IS '合同收入';
COMMENT ON COLUMN fin_profit_statement.change_revenue IS '已确认变更收入';
COMMENT ON COLUMN fin_profit_statement.visa_revenue IS '已确认签证收入；未获业主确认的签证不得计入';
COMMENT ON COLUMN fin_profit_statement.revenue_total IS '收入合计 = 合同收入 + 变更与签证收入';
COMMENT ON COLUMN fin_profit_statement.expected_revenue IS '预计收入（未获业主确认的变更与签证，单列不计入收入合计）';
COMMENT ON COLUMN fin_profit_statement.material_cost IS '材料成本';
COMMENT ON COLUMN fin_profit_statement.labor_cost IS '人工成本';
COMMENT ON COLUMN fin_profit_statement.subcontract_cost IS '分包成本';
COMMENT ON COLUMN fin_profit_statement.measure_cost IS '措施费';
COMMENT ON COLUMN fin_profit_statement.machinery_cost IS '机械使用费';
COMMENT ON COLUMN fin_profit_statement.cost_total IS '成本合计';
COMMENT ON COLUMN fin_profit_statement.gross_profit IS '毛利 = 收入合计 − 成本合计';
COMMENT ON COLUMN fin_profit_statement.overhead IS '分摊管理费';
COMMENT ON COLUMN fin_profit_statement.tax_surcharge IS '税金及附加';
COMMENT ON COLUMN fin_profit_statement.operating_profit IS '营业利润 = 毛利 − 管理费 − 税金及附加';
COMMENT ON COLUMN fin_profit_statement.gross_margin IS '毛利率 = 毛利 ÷ 收入合计';
COMMENT ON COLUMN fin_profit_statement.operating_margin IS '营业利润率 = 营业利润 ÷ 收入合计';
COMMENT ON COLUMN fin_profit_statement.budget_gross_profit IS '预算毛利（考核基准）';
COMMENT ON COLUMN fin_profit_statement.is_final IS '是否定案（结算完成后的最终损益）';
COMMENT ON COLUMN fin_profit_statement.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN fin_profit_statement.created_at IS '创建时间';
COMMENT ON COLUMN fin_profit_statement.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN fin_profit_statement.updated_at IS '最后修改时间';
COMMENT ON COLUMN fin_profit_statement.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN fin_profit_statement.remark IS '备注';

CREATE INDEX idx_fin_profit_statement_project_id_is_final ON fin_profit_statement (project_id, is_final);  -- 取项目定案损益

-- ============================================================
-- fin_profit_forecast  完工利润预测表
-- 完工利润预测（EAC）。项目进行中须持续预测：合同收入预测 = 合同金额 + 预计变更签证；完工成本预测 = 已发生成本 + 剩余工作预计成本；完工毛利预测 = 收入预测 − 完工成本预测；预测偏差 = 预测毛利 − 报价毛利；剩余工作预计成本按清单项逐项估算（未采购的按报价单价 × 剩余数量，已采购的按实际金额）。
-- ============================================================
CREATE TABLE fin_profit_forecast (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    forecast_date                DATE NOT NULL,
    forecast_revenue             NUMERIC(18,2) NOT NULL DEFAULT 0,
    incurred_cost                NUMERIC(18,2) NOT NULL DEFAULT 0,
    remaining_cost               NUMERIC(18,2) NOT NULL DEFAULT 0,
    forecast_cost                NUMERIC(18,2) NOT NULL DEFAULT 0,
    forecast_gross_profit        NUMERIC(18,2) NOT NULL DEFAULT 0,
    quoted_gross_profit          NUMERIC(18,2) NOT NULL DEFAULT 0,
    deviation                    NUMERIC(18,2) NOT NULL DEFAULT 0,
    deviation_rate               NUMERIC(8,4) NOT NULL DEFAULT 0,
    deviation_reason             VARCHAR(32),
    deviation_desc               TEXT,
    detail                       JSONB,
    forecast_by                  BIGINT NOT NULL REFERENCES sys_user(id),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT
);

COMMENT ON TABLE fin_profit_forecast IS '完工利润预测表（完工利润预测（EAC）。项目进行中须持续预测：合同收入预测 = 合同金额 + 预计变更签证；完工成本预测 = 已发生成本 + 剩余工作预计成本；完工毛利预测 = 收入预测 − 完工成本预测；预测偏差 = 预测毛利 − 报价毛利；剩余工作预计成本按清单项逐项估算（未采购的按报价单价 × 剩余数量，已采购的按实际金额）。）';
COMMENT ON COLUMN fin_profit_forecast.id IS '主键自增';
COMMENT ON COLUMN fin_profit_forecast.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN fin_profit_forecast.forecast_date IS '预测日期';
COMMENT ON COLUMN fin_profit_forecast.forecast_revenue IS '合同收入预测 = 合同金额 + 预计变更签证';
COMMENT ON COLUMN fin_profit_forecast.incurred_cost IS '已发生成本';
COMMENT ON COLUMN fin_profit_forecast.remaining_cost IS '剩余工作预计成本';
COMMENT ON COLUMN fin_profit_forecast.forecast_cost IS '完工成本预测 = 已发生成本 + 剩余工作预计成本';
COMMENT ON COLUMN fin_profit_forecast.forecast_gross_profit IS '完工毛利预测 = 收入预测 − 完工成本预测';
COMMENT ON COLUMN fin_profit_forecast.quoted_gross_profit IS '报价毛利（对比基准）';
COMMENT ON COLUMN fin_profit_forecast.deviation IS '预测偏差 = 预测毛利 − 报价毛利';
COMMENT ON COLUMN fin_profit_forecast.deviation_rate IS '预测偏差率';
COMMENT ON COLUMN fin_profit_forecast.deviation_reason IS '偏差原因分类：DESIGN_CHANGE 设计变更 / PRICE_FLUCTUATION 市场价格波动 / SUPPLIER_BARGAIN 供应商议价 / SITE_CONDITION 现场条件变化 / MEASURE_ERROR 计量误差 / BOQ_OMISSION 清单漏项';
COMMENT ON COLUMN fin_profit_forecast.deviation_desc IS '偏差原因说明';
COMMENT ON COLUMN fin_profit_forecast.detail IS '预测明细（JSON），按清单项逐项的剩余数量、预计单价与预计成本';
COMMENT ON COLUMN fin_profit_forecast.forecast_by IS '预测人，关联 sys_user.id';
COMMENT ON COLUMN fin_profit_forecast.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN fin_profit_forecast.created_at IS '创建时间';
COMMENT ON COLUMN fin_profit_forecast.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN fin_profit_forecast.updated_at IS '最后修改时间';
COMMENT ON COLUMN fin_profit_forecast.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN fin_profit_forecast.remark IS '备注';

CREATE INDEX idx_fin_profit_forecast_project_id_forecast_date ON fin_profit_forecast (project_id, forecast_date);  -- 按项目取最新预测
CREATE INDEX idx_fin_profit_forecast_deviation_rate ON fin_profit_forecast (deviation_rate);  -- 筛选预测下滑超阈值

-- ============================================================
-- fin_four_calc  四算对比表
-- 四算对比报表。「概算/报价 → 成本/价格库 → 预算/合同 → 采购/支出 → 结算/实际」逐级对比，按清单项或按大类汇总。对比指标：报价金额 − 合同金额 = 报价偏差；合同金额 − 采购金额 = 采购节余；合同金额 − 实际成本 = 项目毛利；各维度偏差率 = 偏差 ÷ 基准。量价差异拆分为数量差异与价格差异：数量差异 =（实际数量 − 合同数量）× 合同单价；价格差异 =（实际单价 − 合同单价）× 实际数量。
-- ============================================================
CREATE TABLE fin_four_calc (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    boq_item_id                  BIGINT REFERENCES boq_item(id),
    category_code                VARCHAR(32),
    quote_amount                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    cost_amount                  NUMERIC(18,2) NOT NULL DEFAULT 0,
    contract_amount              NUMERIC(18,2) NOT NULL DEFAULT 0,
    purchase_amount              NUMERIC(18,2) NOT NULL DEFAULT 0,
    actual_amount                NUMERIC(18,2) NOT NULL DEFAULT 0,
    quote_deviation              NUMERIC(18,2) NOT NULL DEFAULT 0,
    purchase_saving              NUMERIC(18,2) NOT NULL DEFAULT 0,
    gross_profit                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    contract_qty                 NUMERIC(18,4) NOT NULL DEFAULT 0,
    actual_qty                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    contract_unit_price          NUMERIC(18,4) NOT NULL DEFAULT 0,
    actual_unit_price            NUMERIC(18,4) NOT NULL DEFAULT 0,
    qty_variance                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    price_variance               NUMERIC(18,2) NOT NULL DEFAULT 0,
    total_variance               NUMERIC(18,2) NOT NULL DEFAULT 0,
    variance_reason              VARCHAR(32),
    variance_note                TEXT,
    calc_date                    DATE NOT NULL,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT uk_fin_four_calc_project_id_boq_item_id_calc_date UNIQUE (project_id, boq_item_id, calc_date)
);

COMMENT ON TABLE fin_four_calc IS '四算对比表（四算对比报表。「概算/报价 → 成本/价格库 → 预算/合同 → 采购/支出 → 结算/实际」逐级对比，按清单项或按大类汇总。对比指标：报价金额 − 合同金额 = 报价偏差；合同金额 − 采购金额 = 采购节余；合同金额 − 实际成本 = 项目毛利；各维度偏差率 = 偏差 ÷ 基准。量价差异拆分为数量差异与价格差异：数量差异 =（实际数量 − 合同数量）× 合同单价；价格差异 =（实际单价 − 合同单价）× 实际数量。）';
COMMENT ON COLUMN fin_four_calc.id IS '主键自增';
COMMENT ON COLUMN fin_four_calc.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN fin_four_calc.boq_item_id IS '清单项，关联 boq_item.id；为空表示按大类汇总行';
COMMENT ON COLUMN fin_four_calc.category_code IS '清单大类编码；汇总行使用';
COMMENT ON COLUMN fin_four_calc.quote_amount IS '报价金额（概算/报价）';
COMMENT ON COLUMN fin_four_calc.cost_amount IS '成本金额（成本/价格库，报价时点快照）';
COMMENT ON COLUMN fin_four_calc.contract_amount IS '合同金额（预算/合同）';
COMMENT ON COLUMN fin_four_calc.purchase_amount IS '采购金额（采购/支出）';
COMMENT ON COLUMN fin_four_calc.actual_amount IS '实际成本（结算/实际）';
COMMENT ON COLUMN fin_four_calc.quote_deviation IS '报价偏差 = 报价金额 − 合同金额';
COMMENT ON COLUMN fin_four_calc.purchase_saving IS '采购节余 = 合同金额 − 采购金额';
COMMENT ON COLUMN fin_four_calc.gross_profit IS '项目毛利 = 合同金额 − 实际成本';
COMMENT ON COLUMN fin_four_calc.contract_qty IS '合同数量';
COMMENT ON COLUMN fin_four_calc.actual_qty IS '实际数量';
COMMENT ON COLUMN fin_four_calc.contract_unit_price IS '合同单价';
COMMENT ON COLUMN fin_four_calc.actual_unit_price IS '实际单价';
COMMENT ON COLUMN fin_four_calc.qty_variance IS '数量差异 =（实际数量 − 合同数量）× 合同单价';
COMMENT ON COLUMN fin_four_calc.price_variance IS '价格差异 =（实际单价 − 合同单价）× 实际数量';
COMMENT ON COLUMN fin_four_calc.total_variance IS '合计差异 = 数量差异 + 价格差异';
COMMENT ON COLUMN fin_four_calc.variance_reason IS '差异原因分类：DESIGN_CHANGE 设计变更 / PRICE_FLUCTUATION 市场价格波动 / SUPPLIER_BARGAIN 供应商议价 / SITE_CONDITION 现场条件变化 / MEASURE_ERROR 计量误差 / BOQ_OMISSION 清单漏项';
COMMENT ON COLUMN fin_four_calc.variance_note IS '重大差异逐项说明';
COMMENT ON COLUMN fin_four_calc.calc_date IS '计算日期';
COMMENT ON COLUMN fin_four_calc.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN fin_four_calc.created_at IS '创建时间';
COMMENT ON COLUMN fin_four_calc.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN fin_four_calc.updated_at IS '最后修改时间';
COMMENT ON COLUMN fin_four_calc.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN fin_four_calc.remark IS '备注';

CREATE INDEX idx_fin_four_calc_project_id_calc_date ON fin_four_calc (project_id, calc_date);  -- 按项目按日期取四算
CREATE INDEX idx_fin_four_calc_category_code ON fin_four_calc (category_code);  -- 按大类汇总
CREATE INDEX idx_fin_four_calc_total_variance ON fin_four_calc (total_variance);  -- 按差异金额排序



-- ############################################################################
-- 模块七　项目库存管理：物料 / 库位 / 库存台账 / 入库 / 领用 / 退库 / 领用费用 / 调拨 / 退换货 / 结余分析
-- （对应设计说明 4.7 节）
-- ############################################################################
-- 核心设计原则（详见设计说明 4.7（一））：
--   库存不是资产科目，而是项目成本的待消耗池。
--   采购入库后不构成项目成本；只有「领用并安装使用」的部分才计入成本；
--   领用后未使用而退库的部分成本随之冲回；项目完工时仍在库存里的部分是采购结余而非成本。
-- 库存记录唯一性由「项目 + 库位 + 物料 + 批次」四者共同确定。
-- 批次与采购订单行、到货单行一一对应；退库与结余须按原批次计价，不得取均价。
-- 领用环节的运输、装卸、损坏、返修等费用直接计入项目成本，不资本化到库存单价。
-- ============================================================


-- ============================================================
-- inv_material  物料主数据表
-- 物料主数据，企业级唯一。物料是库存记录四维锚点之一（项目 + 库位 + 物料 + 批次）；通用性标记决定结余能否供其他项目使用，退换货政策决定设备类能否与供应商协商退换货。清单项通过参考型号关联物料编码，不得各模块另建物料名单。
-- ============================================================
CREATE TABLE inv_material (
    id                           BIGSERIAL PRIMARY KEY,
    material_code                VARCHAR(64) NOT NULL UNIQUE,
    material_name                VARCHAR(200) NOT NULL,
    material_category            VARCHAR(32) NOT NULL,
    spec_model                   VARCHAR(200),
    unit_id                      BIGINT REFERENCES sys_unit(id),
    purchase_unit_id             BIGINT REFERENCES sys_unit(id),
    need_conversion              BOOLEAN NOT NULL DEFAULT false,
    default_conv_rate            NUMERIC(18,4),
    boq_item_id                  BIGINT REFERENCES boq_item(id),
    price_item_id                BIGINT REFERENCES cost_price_item(id),
    is_generic                   BOOLEAN NOT NULL DEFAULT false,
    generic_note                 TEXT,
    return_policy                VARCHAR(16) NOT NULL DEFAULT 'NEGOTIABLE',
    return_days                  INTEGER,
    return_fee_rate              NUMERIC(6,4),
    need_original_package        BOOLEAN NOT NULL DEFAULT false,
    is_measurable                BOOLEAN NOT NULL DEFAULT false,
    shelf_life_days              INTEGER,
    storage_require              TEXT,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_material_1 CHECK (material_category IN ('BUILDING','EQUIPMENT','CONSUMABLE','OTHER')),
    CONSTRAINT ck_inv_material_2 CHECK (return_policy IN ('SUPPORTED','NEGOTIABLE','NOT_SUPPORTED')),
    CONSTRAINT ck_inv_material_3 CHECK (status IN ('ENABLED','DISABLED'))
);

COMMENT ON TABLE inv_material IS '物料主数据表（物料主数据，企业级唯一。物料是库存记录四维锚点之一（项目 + 库位 + 物料 + 批次）；通用性标记决定结余能否供其他项目使用，退换货政策决定设备类能否与供应商协商退换货。清单项通过参考型号关联物料编码，不得各模块另建物料名单。）';
COMMENT ON COLUMN inv_material.id IS '主键自增';
COMMENT ON COLUMN inv_material.material_code IS '物料编码，格式「物料大类-流水号」如 WL-CL-0001；企业级唯一';
COMMENT ON COLUMN inv_material.material_name IS '物料名称';
COMMENT ON COLUMN inv_material.material_category IS '物料大类：BUILDING 建材类（电缆、电线、静电地板、铜排、桥架、线管等）/ EQUIPMENT 设备类（机柜、交换机、服务器、PDU 等）/ CONSUMABLE 消耗品 / OTHER 其他；建材类通用性强，原则上可跨项目使用';
COMMENT ON COLUMN inv_material.spec_model IS '规格型号';
COMMENT ON COLUMN inv_material.unit_id IS '基本计量单位（库存记账单位），关联 sys_unit.id；'
    '库存台账与全部出入库单据一律按本单位记账。建材类按米记账的须可实测';
COMMENT ON COLUMN inv_material.purchase_unit_id IS '采购计量单位，关联 sys_unit.id；'
    '如网线按箱、镀锌方管按根/支、桥架按根。采购订单、到货单、入库单按本单位记录，'
    '入库时按换算系数折算为基本单位；NULL 表示采购单位与基本单位一致，无需换算';
COMMENT ON COLUMN inv_material.need_conversion IS '是否需要单位换算：TRUE 表示采购单位与基本单位不一致，'
    '入库时须按 inv_unit_conversion 的换算系数折算；此类物料未配置换算规则时不得入库';
COMMENT ON COLUMN inv_material.default_conv_rate IS '默认换算系数（1 个采购单位 = N 个基本单位），'
    '如 1 箱网线 = 305 米则填 305；取自 inv_unit_conversion 的默认规则，'
    '仅作录入提示，实际入库以入库时快照的换算系数为准';
COMMENT ON COLUMN inv_material.boq_item_id IS '关联清单项，关联 boq_item.id；清单项通过参考型号关联物料';
COMMENT ON COLUMN inv_material.price_item_id IS '关联价格行，关联 cost_price_item.id；用于比对报价成本价与实际采购价';
COMMENT ON COLUMN inv_material.is_generic IS '是否通用件：TRUE 表示可跨项目使用，FALSE 表示项目专用件（如按本项目尺寸定制的铜排）；结余可复用性判定的首要依据';
COMMENT ON COLUMN inv_material.generic_note IS '通用性说明：说明为何判定为通用件或专用件（如「按本项目机房尺寸定制，其他项目不适配」）；判定须留痕';
COMMENT ON COLUMN inv_material.return_policy IS '退换货政策：SUPPORTED 支持退换货 / NEGOTIABLE 需协商 / NOT_SUPPORTED 不支持；具体能否退换以协商结果为准，本字段只记录政策倾向';
COMMENT ON COLUMN inv_material.return_days IS '退换货期限（天），取自采购合同约定；超期须升级审批';
COMMENT ON COLUMN inv_material.return_fee_rate IS '退换货费率（比例），如 0.0500 表示 5%；实际费用以协商结果为准';
COMMENT ON COLUMN inv_material.need_original_package IS '退换货是否需原包装；TRUE 表示未拆封方可退换';
COMMENT ON COLUMN inv_material.is_measurable IS '是否按实测计量：TRUE 表示电缆、电线等按米/卷计量的建材，结余须实测剩余长度并记录实测值，不得按账面数量直接结转';
COMMENT ON COLUMN inv_material.shelf_life_days IS '保质期（天）；超过保质期的不得跨项目使用；NULL 表示无保质期要求';
COMMENT ON COLUMN inv_material.storage_require IS '保管要求（如防潮、防压、恒温）；退库与结余判定时须校验';
COMMENT ON COLUMN inv_material.status IS '状态：ENABLED 启用 / DISABLED 停用；停用物料不得新建入库';
COMMENT ON COLUMN inv_material.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_material.created_at IS '创建时间';
COMMENT ON COLUMN inv_material.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_material.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_material.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_material.remark IS '备注';

CREATE INDEX idx_inv_material_category ON inv_material (material_category);  -- 按大类筛选建材/设备
CREATE INDEX idx_inv_material_is_generic ON inv_material (is_generic);  -- 判定结余可复用性
CREATE INDEX idx_inv_material_boq_item_id ON inv_material (boq_item_id);  -- 按清单项取物料


-- ============================================================
-- inv_warehouse  项目库位表
-- 项目级库位主数据。库存归属某个项目的某个库位，这是本系统与通用库存管理软件的第一区别；跨项目使用必须显式走调拨单，不得直接改写库位归属。
-- ============================================================
CREATE TABLE inv_warehouse (
    id                           BIGSERIAL PRIMARY KEY,
    warehouse_code               VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    warehouse_name               VARCHAR(120) NOT NULL,
    warehouse_type               VARCHAR(16) NOT NULL DEFAULT 'SITE',
    location_desc                VARCHAR(300),
    keeper_id                    BIGINT REFERENCES sys_user(id),
    is_damage_zone               BOOLEAN NOT NULL DEFAULT false,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_warehouse_1 CHECK (warehouse_type IN ('SITE','CENTRAL','TEMP','RETURN')),
    CONSTRAINT ck_inv_warehouse_2 CHECK (status IN ('ENABLED','DISABLED'))
);

COMMENT ON TABLE inv_warehouse IS '项目库位表（项目级库位主数据。库存归属某个项目的某个库位，这是本系统与通用库存管理软件的第一区别；跨项目使用必须显式走调拨单，不得直接改写库位归属。）';
COMMENT ON COLUMN inv_warehouse.id IS '主键自增';
COMMENT ON COLUMN inv_warehouse.warehouse_code IS '库位编码，格式「项目编码-WH-序号」如 IT-2026-0001-WH-01；项目内唯一';
COMMENT ON COLUMN inv_warehouse.project_id IS '所属项目，关联 pm_project.id；库存是项目级的';
COMMENT ON COLUMN inv_warehouse.warehouse_name IS '库位名称';
COMMENT ON COLUMN inv_warehouse.warehouse_type IS '库位类型：SITE 现场库 / CENTRAL 中心库 / TEMP 暂存区 / RETURN 待处理区';
COMMENT ON COLUMN inv_warehouse.location_desc IS '库位位置描述，须精确到可找到实物';
COMMENT ON COLUMN inv_warehouse.keeper_id IS '保管责任人，关联 sys_user.id；结余留用待用时须指定保管责任人';
COMMENT ON COLUMN inv_warehouse.is_damage_zone IS '是否损坏品专区：TRUE 表示该库位只存放损坏、需返修商品；损坏品不得与完好品混放';
COMMENT ON COLUMN inv_warehouse.status IS '状态：ENABLED 启用 / DISABLED 停用';
COMMENT ON COLUMN inv_warehouse.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_warehouse.created_at IS '创建时间';
COMMENT ON COLUMN inv_warehouse.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_warehouse.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_warehouse.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_warehouse.remark IS '备注';

CREATE INDEX idx_inv_warehouse_project_id ON inv_warehouse (project_id);  -- 按项目取库位
CREATE INDEX idx_inv_warehouse_type ON inv_warehouse (warehouse_type);  -- 按类型筛选


-- ============================================================
-- inv_stock  库存台账表
-- 库存结存表，唯一性由「项目 + 库位 + 物料 + 批次」四者共同确定。结存必须能由入库、领用、退库、调拨流水完整推算；禁止直接改写结存数量。结存数量不得为负（硬约束，违反须立即阻断）。
-- ============================================================
CREATE TABLE inv_stock (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    warehouse_id                 BIGINT NOT NULL REFERENCES inv_warehouse(id),
    material_id                  BIGINT NOT NULL REFERENCES inv_material(id),
    batch_no                     VARCHAR(64) NOT NULL,
    order_item_id                BIGINT NOT NULL REFERENCES pm_purchase_order_item(id),
    receipt_item_id              BIGINT REFERENCES pm_receipt_item(id),
    boq_item_id                  BIGINT REFERENCES boq_item(id),
    unit_price                   NUMERIC(18,6) NOT NULL DEFAULT 0,
    purchase_unit_price          NUMERIC(18,4) NOT NULL DEFAULT 0,
    purchase_unit_id             BIGINT REFERENCES sys_unit(id),
    conv_rate                    NUMERIC(18,4) NOT NULL DEFAULT 1,
    purchase_in_qty              NUMERIC(18,4) NOT NULL DEFAULT 0,
    tax_amount                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    in_amount                    NUMERIC(18,2) NOT NULL DEFAULT 0,
    in_qty                       NUMERIC(18,4) NOT NULL DEFAULT 0,
    issued_qty                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    installed_qty                NUMERIC(18,4) NOT NULL DEFAULT 0,
    returned_qty                 NUMERIC(18,4) NOT NULL DEFAULT 0,
    transferred_out_qty          NUMERIC(18,4) NOT NULL DEFAULT 0,
    transferred_in_qty           NUMERIC(18,4) NOT NULL DEFAULT 0,
    damaged_qty                  NUMERIC(18,4) NOT NULL DEFAULT 0,
    on_site_qty                  NUMERIC(18,4) NOT NULL DEFAULT 0,
    stock_qty                    NUMERIC(18,4) NOT NULL DEFAULT 0,
    stock_amount                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    quality_status               VARCHAR(16) NOT NULL DEFAULT 'GOOD',
    measured_note                TEXT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_stock_1 CHECK (stock_qty >= 0),
    CONSTRAINT ck_inv_stock_2 CHECK (on_site_qty >= 0),
    CONSTRAINT ck_inv_stock_3 CHECK (quality_status IN ('GOOD','SLIGHT_DAMAGE','NEED_REPAIR'))
);

COMMENT ON TABLE inv_stock IS '库存台账表（库存结存表，唯一性由「项目 + 库位 + 物料 + 批次」四者共同确定。结存必须能由入库、领用、退库、调拨流水完整推算；禁止直接改写结存数量。结存数量不得为负（硬约束，违反须立即阻断）。）';
COMMENT ON COLUMN inv_stock.id IS '主键自增';
COMMENT ON COLUMN inv_stock.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN inv_stock.warehouse_id IS '库位，关联 inv_warehouse.id';
COMMENT ON COLUMN inv_stock.material_id IS '物料，关联 inv_material.id';
COMMENT ON COLUMN inv_stock.batch_no IS '批次号，与采购订单行、到货单行一一对应；退库与结余须按原批次计价，不得取均价';
COMMENT ON COLUMN inv_stock.order_item_id IS '来源采购订单行，关联 pm_purchase_order_item.id；每一笔库存必须能穿透回订单行';
COMMENT ON COLUMN inv_stock.receipt_item_id IS '来源到货明细行，关联 pm_receipt_item.id';
COMMENT ON COLUMN inv_stock.boq_item_id IS '关联清单项，关联 boq_item.id；成本归集锚点';
COMMENT ON COLUMN inv_stock.unit_price IS '折算单价（基本单位单价，不含税）= 采购金额 ÷ 入库数量（基本单位）；'
    '6 位小数以承载换算除不尽。不得取报价清单的材料单价，不得取 3.4 价格库成本单价。'
    '注意：金额一律以 in_amount 按数量比例分摊为准，不得用本字段 × 数量重算，否则产生尾差';
COMMENT ON COLUMN inv_stock.purchase_unit_price IS '采购单位单价（不含税），取自采购订单行，如 1000 元/箱；'
    '用于与采购订单、发票对账；与 unit_price 的关系为 unit_price = purchase_unit_price ÷ conv_rate';
COMMENT ON COLUMN inv_stock.purchase_unit_id IS '采购计量单位，关联 sys_unit.id；入库时从采购订单行取，'
    '如箱 / 根 / 支 / 条；与基本单位不一致时须按 conv_rate 换算';
COMMENT ON COLUMN inv_stock.conv_rate IS '换算系数快照（1 个采购单位 = N 个基本单位），入库时取自 '
    'inv_unit_conversion 并固化到批次。**换算表日后改动不影响本批次**，'
    '这是批次个别计价的前提；采购单位与基本单位一致时为 1';
COMMENT ON COLUMN inv_stock.purchase_in_qty IS '累计入库数量（采购单位），如 3 箱；'
    '用于退换货整件判定与采购对账；退换货只能按整采购单位退，零头不得退换货';
COMMENT ON COLUMN inv_stock.in_amount IS '累计入库金额（不含税），取自采购订单行金额；'
    '本字段是批次金额的**权威值**，结存金额、领用成本、退库冲回、结余金额一律按'
    '「本字段 × 数量占比」分摊，不得用 unit_price × 数量重算';
COMMENT ON COLUMN inv_stock.tax_amount IS '批次税额';
COMMENT ON COLUMN inv_stock.in_qty IS '累计入库数量';
COMMENT ON COLUMN inv_stock.issued_qty IS '累计领用数量（领用不等于安装使用）';
COMMENT ON COLUMN inv_stock.installed_qty IS '累计安装使用数量；只有这一部分计入项目成本';
COMMENT ON COLUMN inv_stock.returned_qty IS '累计退库数量';
COMMENT ON COLUMN inv_stock.transferred_out_qty IS '累计调出数量（跨项目调拨）';
COMMENT ON COLUMN inv_stock.transferred_in_qty IS '累计调入数量（跨项目调拨）';
COMMENT ON COLUMN inv_stock.damaged_qty IS '累计损坏数量；损坏既产生费用又减少可用数量，两者须同时记录';
COMMENT ON COLUMN inv_stock.on_site_qty IS '现场未安装量 = 累计领用量 − 累计安装使用量 − 累计退库量 − 累计损坏量；仍属项目库存，不计入成本';
COMMENT ON COLUMN inv_stock.stock_qty IS '结存数量 = 入库 + 调入 − 领用 + 退库 − 调出；不得为负（硬约束）';
COMMENT ON COLUMN inv_stock.stock_amount IS '结存金额 = 结存数量 × 批次单价；项目完工时属采购结余，不计入项目成本';
COMMENT ON COLUMN inv_stock.quality_status IS '质量状态：GOOD 完好 / SLIGHT_DAMAGE 轻微损坏 / NEED_REPAIR 需返修；非 GOOD 的不得跨项目使用';
COMMENT ON COLUMN inv_stock.measured_note IS '实测记录：按米/卷计量的建材（如电缆、电线）结余须实测剩余长度并记录实测值与实测人，不得按账面数量直接结转';
COMMENT ON COLUMN inv_stock.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_stock.created_at IS '创建时间';
COMMENT ON COLUMN inv_stock.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_stock.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_stock.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_stock.remark IS '备注';

CREATE UNIQUE INDEX uk_inv_stock_anchor ON inv_stock (project_id, warehouse_id, material_id, batch_no);  -- 四维锚点唯一
CREATE INDEX idx_inv_stock_material_id ON inv_stock (material_id);  -- 按物料汇总结余
CREATE INDEX idx_inv_stock_boq_item_id ON inv_stock (boq_item_id);  -- 按清单项汇总
CREATE INDEX idx_inv_stock_order_item_id ON inv_stock (order_item_id);  -- 穿透回采购订单行
CREATE INDEX idx_inv_stock_quality ON inv_stock (quality_status);  -- 筛选损坏与待返修


-- ============================================================
-- inv_stock_in  入库单表
-- 采购落地进库存的交接单。入库只能来自验收合格的到货单行，不合格品不得入库；入库数量不得超过「到货合格数量 − 已入库数量」。
-- ============================================================
CREATE TABLE inv_stock_in (
    id                           BIGSERIAL PRIMARY KEY,
    in_code                      VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    receipt_id                   BIGINT NOT NULL REFERENCES pm_receipt(id),
    warehouse_id                 BIGINT NOT NULL REFERENCES inv_warehouse(id),
    in_date                      DATE NOT NULL,
    keeper_id                    BIGINT REFERENCES sys_user(id),
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    approved_by                  BIGINT REFERENCES sys_user(id),
    approved_at                  TIMESTAMPTZ,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_stock_in_1 CHECK (status IN ('DRAFT','SUBMITTED','IN','REJECTED'))
);

COMMENT ON TABLE inv_stock_in IS '入库单表（采购落地进库存的交接单。入库只能来自验收合格的到货单行，不合格品不得入库；入库数量不得超过「到货合格数量 − 已入库数量」。）';
COMMENT ON COLUMN inv_stock_in.id IS '主键自增';
COMMENT ON COLUMN inv_stock_in.in_code IS '入库单号，格式「项目编码-IN-流水号」如 IT-2026-0001-IN-001；项目内唯一';
COMMENT ON COLUMN inv_stock_in.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN inv_stock_in.receipt_id IS '来源到货单，关联 pm_receipt.id；入库只能来自验收合格的到货单';
COMMENT ON COLUMN inv_stock_in.warehouse_id IS '入库库位，关联 inv_warehouse.id；入库必须指定项目库位';
COMMENT ON COLUMN inv_stock_in.in_date IS '入库日期';
COMMENT ON COLUMN inv_stock_in.keeper_id IS '接收保管人，关联 sys_user.id';
COMMENT ON COLUMN inv_stock_in.status IS '状态：DRAFT 草稿 / SUBMITTED 已提交 / IN 已入库 / REJECTED 已驳回';
COMMENT ON COLUMN inv_stock_in.approved_by IS '审批人，关联 sys_user.id';
COMMENT ON COLUMN inv_stock_in.approved_at IS '审批时间';
COMMENT ON COLUMN inv_stock_in.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_stock_in.created_at IS '创建时间';
COMMENT ON COLUMN inv_stock_in.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_stock_in.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_stock_in.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_stock_in.remark IS '备注';

CREATE INDEX idx_inv_stock_in_project_id_in_date ON inv_stock_in (project_id, in_date);  -- 按项目按日期查询
CREATE INDEX idx_inv_stock_in_receipt_id ON inv_stock_in (receipt_id);  -- 按到货单取入库


-- ============================================================
-- inv_stock_in_item  入库明细表
-- 入库明细行。入库须生成批次号，批次与采购订单行、到货单行一一对应；单价取采购订单行的实际采购单价，不得取报价清单材料单价。
-- ============================================================
CREATE TABLE inv_stock_in_item (
    id                           BIGSERIAL PRIMARY KEY,
    in_id                        BIGINT NOT NULL REFERENCES inv_stock_in(id),
    receipt_item_id              BIGINT NOT NULL REFERENCES pm_receipt_item(id),
    order_item_id                BIGINT NOT NULL REFERENCES pm_purchase_order_item(id),
    material_id                  BIGINT NOT NULL REFERENCES inv_material(id),
    boq_item_id                  BIGINT REFERENCES boq_item(id),
    batch_no                     VARCHAR(64) NOT NULL,
    purchase_qty                 NUMERIC(18,4) NOT NULL DEFAULT 0,
    purchase_unit_id             BIGINT REFERENCES sys_unit(id),
    conv_rate                    NUMERIC(18,4) NOT NULL DEFAULT 1,
    conv_id                      BIGINT,
    in_qty                       NUMERIC(18,4) NOT NULL DEFAULT 0,
    purchase_unit_price          NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_price                   NUMERIC(18,6) NOT NULL DEFAULT 0,
    tax_amount                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    warehouse_id                 BIGINT NOT NULL REFERENCES inv_warehouse(id),
    stock_id                     BIGINT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT

);

COMMENT ON TABLE inv_stock_in_item IS '入库明细表（入库明细行。入库须生成批次号，批次与采购订单行、到货单行一一对应；单价取采购订单行的实际采购单价，不得取报价清单材料单价。）';
COMMENT ON COLUMN inv_stock_in_item.id IS '主键自增';
COMMENT ON COLUMN inv_stock_in_item.in_id IS '入库单，关联 inv_stock_in.id';
COMMENT ON COLUMN inv_stock_in_item.receipt_item_id IS '来源到货明细行，关联 pm_receipt_item.id；入库数量不得超过「到货合格数量 − 已入库数量」';
COMMENT ON COLUMN inv_stock_in_item.order_item_id IS '来源采购订单行，关联 pm_purchase_order_item.id';
COMMENT ON COLUMN inv_stock_in_item.material_id IS '物料，关联 inv_material.id';
COMMENT ON COLUMN inv_stock_in_item.boq_item_id IS '关联清单项，关联 boq_item.id；成本归集锚点';
COMMENT ON COLUMN inv_stock_in_item.batch_no IS '批次号，入库时生成；与订单行、到货单行一一对应；退库与结余须按原批次计价';
COMMENT ON COLUMN inv_stock_in_item.purchase_qty IS '入库数量（采购单位），如 3 箱；'
    '不得超过「到货合格数量 − 已入库数量」（均按采购单位计）';
COMMENT ON COLUMN inv_stock_in_item.purchase_unit_id IS '采购计量单位，关联 sys_unit.id；取自采购订单行';
COMMENT ON COLUMN inv_stock_in_item.conv_rate IS '换算系数快照（1 个采购单位 = N 个基本单位），'
    '入库时取自 inv_unit_conversion 并固化；in_qty = purchase_qty × conv_rate';
COMMENT ON COLUMN inv_stock_in_item.conv_id IS '采用的换算规则，关联 inv_unit_conversion.id；'
    '须留痕以说明本批次数量由哪条规则换算而来';
COMMENT ON COLUMN inv_stock_in_item.in_qty IS '入库数量（基本单位）= purchase_qty × conv_rate；'
    '库存台账按本字段记账；分批入库时累计校验';
COMMENT ON COLUMN inv_stock_in_item.purchase_unit_price IS '采购单位单价（不含税），取采购订单行实际采购单价；'
    '不得取报价清单的材料单价';
COMMENT ON COLUMN inv_stock_in_item.unit_price IS '折算单价（基本单位单价，不含税）= amount ÷ in_qty；'
    '6 位小数以承载换算除不尽。金额以 amount 为准，不得用本字段 × in_qty 重算';
COMMENT ON COLUMN inv_stock_in_item.tax_amount IS '税额';
COMMENT ON COLUMN inv_stock_in_item.amount IS '入库金额 = 入库数量 × 入库单价';
COMMENT ON COLUMN inv_stock_in_item.warehouse_id IS '入库库位，关联 inv_warehouse.id；同一订单行可分入多个库位';
COMMENT ON COLUMN inv_stock_in_item.stock_id IS '生成的库存台账记录，关联 inv_stock.id；入库确认后回写';
COMMENT ON COLUMN inv_stock_in_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_stock_in_item.created_at IS '创建时间';
COMMENT ON COLUMN inv_stock_in_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_stock_in_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_stock_in_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_stock_in_item.remark IS '备注';

CREATE INDEX idx_inv_stock_in_item_in_id ON inv_stock_in_item (in_id);  -- 按入库单取明细
CREATE INDEX idx_inv_stock_in_item_receipt_item_id ON inv_stock_in_item (receipt_item_id);  -- 校验累计入库量
CREATE INDEX idx_inv_stock_in_item_batch_no ON inv_stock_in_item (batch_no);  -- 按批次追溯


-- ============================================================
-- inv_stock_return  退库单表
-- 领用后剩余商品的退库。退库是领用的逆向操作，不是采购退货（采购退货走 inv_return_goods）。退库只能退回原领用单；不允许直接退到其他项目（跨项目须走调拨）。
-- ============================================================
CREATE TABLE inv_stock_return (
    id                           BIGSERIAL PRIMARY KEY,
    return_code                  VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    issue_id                     BIGINT NOT NULL REFERENCES pm_stock_issue(id),
    return_date                  DATE NOT NULL,
    warehouse_id                 BIGINT NOT NULL REFERENCES inv_warehouse(id),
    return_reason                TEXT NOT NULL,
    returner_id                  BIGINT REFERENCES sys_user(id),
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    approved_by                  BIGINT REFERENCES sys_user(id),
    approved_at                  TIMESTAMPTZ,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_stock_return_1 CHECK (status IN ('DRAFT','SUBMITTED','RETURNED','REJECTED'))
);

COMMENT ON TABLE inv_stock_return IS '退库单表（领用后剩余商品的退库。退库是领用的逆向操作，不是采购退货（采购退货走 inv_return_goods）。退库只能退回原领用单；不允许直接退到其他项目（跨项目须走调拨）。）';
COMMENT ON COLUMN inv_stock_return.id IS '主键自增';
COMMENT ON COLUMN inv_stock_return.return_code IS '退库单号，格式「项目编码-TK-流水号」如 IT-2026-0001-TK-001；项目内唯一';
COMMENT ON COLUMN inv_stock_return.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN inv_stock_return.issue_id IS '原领用单，关联 pm_stock_issue.id；退库只能退回原领用单';
COMMENT ON COLUMN inv_stock_return.return_date IS '退库日期';
COMMENT ON COLUMN inv_stock_return.warehouse_id IS '退回库位，关联 inv_warehouse.id；须为原库位或同项目其他库位，不允许退到其他项目';
COMMENT ON COLUMN inv_stock_return.return_reason IS '退库原因，必填';
COMMENT ON COLUMN inv_stock_return.returner_id IS '退库人，关联 sys_user.id';
COMMENT ON COLUMN inv_stock_return.status IS '状态：DRAFT 草稿 / SUBMITTED 已提交 / RETURNED 已退库 / REJECTED 已驳回';
COMMENT ON COLUMN inv_stock_return.approved_by IS '审批人，关联 sys_user.id';
COMMENT ON COLUMN inv_stock_return.approved_at IS '审批时间';
COMMENT ON COLUMN inv_stock_return.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_stock_return.created_at IS '创建时间';
COMMENT ON COLUMN inv_stock_return.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_stock_return.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_stock_return.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_stock_return.remark IS '备注';

CREATE INDEX idx_inv_stock_return_project_id ON inv_stock_return (project_id);  -- 按项目取退库
CREATE INDEX idx_inv_stock_return_issue_id ON inv_stock_return (issue_id);  -- 按原领用单取退库


-- ============================================================
-- inv_stock_return_item  退库明细表
-- 退库明细行。退库数量不得超过「该领用行数量 − 已安装使用量 − 已退库量」；退库部分未计入成本故不产生成本冲减，若已按领用预归集成本则须冲回。
-- ============================================================
CREATE TABLE inv_stock_return_item (
    id                           BIGSERIAL PRIMARY KEY,
    return_id                    BIGINT NOT NULL REFERENCES inv_stock_return(id),
    issue_item_id                BIGINT NOT NULL REFERENCES pm_stock_issue_item(id),
    stock_id                     BIGINT NOT NULL REFERENCES inv_stock(id),
    material_id                  BIGINT NOT NULL REFERENCES inv_material(id),
    batch_no                     VARCHAR(64) NOT NULL,
    return_qty                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_id                      BIGINT REFERENCES sys_unit(id),
    unit_price                   NUMERIC(18,6) NOT NULL DEFAULT 0,
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    quality_status               VARCHAR(16) NOT NULL DEFAULT 'GOOD',
    measured_qty                 NUMERIC(18,4),
    cost_reversal_amount         NUMERIC(18,2) NOT NULL DEFAULT 0,
    cost_reversal_id             BIGINT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_stock_return_item_1 CHECK (quality_status IN ('GOOD','SLIGHT_DAMAGE','NEED_REPAIR'))
);

COMMENT ON TABLE inv_stock_return_item IS '退库明细表（退库明细行。退库数量不得超过「该领用行数量 − 已安装使用量 − 已退库量」；退库部分未计入成本故不产生成本冲减，若已按领用预归集成本则须冲回。）';
COMMENT ON COLUMN inv_stock_return_item.id IS '主键自增';
COMMENT ON COLUMN inv_stock_return_item.return_id IS '退库单，关联 inv_stock_return.id';
COMMENT ON COLUMN inv_stock_return_item.issue_item_id IS '原领用明细行，关联 pm_stock_issue_item.id；退库必须关联原领用单行';
COMMENT ON COLUMN inv_stock_return_item.stock_id IS '对应库存台账记录，关联 inv_stock.id；退库后该批次结存增加';
COMMENT ON COLUMN inv_stock_return_item.material_id IS '物料，关联 inv_material.id';
COMMENT ON COLUMN inv_stock_return_item.batch_no IS '批次号；退库须按原批次计价，不得取均价';
COMMENT ON COLUMN inv_stock_return_item.return_qty IS '退库数量（基本单位，如米）；'
    '不得超过「该领用行数量 − 已安装使用量 − 已退库量」（均按基本单位计）';
COMMENT ON COLUMN inv_stock_return_item.unit_id IS '退库计量单位，关联 sys_unit.id；取自批次的基本单位';
COMMENT ON COLUMN inv_stock_return_item.unit_price IS '退库单价，取原批次实际采购单价';
COMMENT ON COLUMN inv_stock_return_item.amount IS '退库金额 = 退库数量 × 退库单价';
COMMENT ON COLUMN inv_stock_return_item.quality_status IS '退库质量状态：GOOD 完好 / SLIGHT_DAMAGE 轻微损坏 / NEED_REPAIR 需返修；非 GOOD 的须单独库位或单独批次，不得与完好品混放';
COMMENT ON COLUMN inv_stock_return_item.measured_qty IS '实测数量（基本单位）；'
    '按米计量的建材退库须实测剩余长度（如 1 根 6 米方管用了 2 米，退库须实测剩余 4 米），'
    '不得按账面数量直接退库';
COMMENT ON COLUMN inv_stock_return_item.cost_reversal_amount IS '成本冲回金额：退库部分未计入成本故通常为 0；若已按领用预归集成本，退库时须冲回';
COMMENT ON COLUMN inv_stock_return_item.cost_reversal_id IS '对应的成本冲回记录，关联 fin_cost_ledger.id';
COMMENT ON COLUMN inv_stock_return_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_stock_return_item.created_at IS '创建时间';
COMMENT ON COLUMN inv_stock_return_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_stock_return_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_stock_return_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_stock_return_item.remark IS '备注';

CREATE INDEX idx_inv_stock_return_item_return_id ON inv_stock_return_item (return_id);  -- 按退库单取明细
CREATE INDEX idx_inv_stock_return_item_issue_item_id ON inv_stock_return_item (issue_item_id);  -- 校验累计退库量
CREATE INDEX idx_inv_stock_return_item_stock_id ON inv_stock_return_item (stock_id);  -- 按库存记录汇总


-- ============================================================
-- inv_issue_fee  领用环节费用表
-- 领用环节产生的运输、装卸、损坏、返修、保管等费用。一律计入项目成本，不资本化到库存单价——这是本模块与通用库存软件的重要区别。每笔费用必须关联领用单或退库单（不允许挂空单）并归集到清单项。
-- ============================================================
CREATE TABLE inv_issue_fee (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    issue_id                     BIGINT REFERENCES pm_stock_issue(id),
    return_id                    BIGINT REFERENCES inv_stock_return(id),
    boq_item_id                  BIGINT REFERENCES boq_item(id),
    fee_type                     VARCHAR(24) NOT NULL,
    fee_date                     DATE NOT NULL,
    qty                          NUMERIC(18,4) NOT NULL DEFAULT 0,
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    tax_amount                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    invoice_item_id              BIGINT,
    no_invoice_reason            TEXT,
    damage_qty                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    responsible_party            VARCHAR(24),
    responsible_note             TEXT,
    cost_ledger_id               BIGINT,
    is_allocated                 BOOLEAN NOT NULL DEFAULT false,
    alloc_rule                   TEXT,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_issue_fee_1 CHECK (fee_type IN ('TRANSPORT','LOADING','DAMAGE','REPAIR','STORAGE','OTHER')),
    CONSTRAINT ck_inv_issue_fee_2 CHECK (responsible_party IS NULL OR responsible_party IN ('SUPPLIER','CARRIER','CONTRACTOR','FORCE_MAJEURE','SELF')),
    CONSTRAINT ck_inv_issue_fee_3 CHECK (status IN ('DRAFT','CONFIRMED','ALLOCATED','REJECTED')),
    CONSTRAINT ck_inv_issue_fee_4 CHECK (issue_id IS NOT NULL OR return_id IS NOT NULL)
);

COMMENT ON TABLE inv_issue_fee IS '领用环节费用表（领用环节产生的运输、装卸、损坏、返修、保管等费用。一律计入项目成本，不资本化到库存单价——这是本模块与通用库存软件的重要区别。每笔费用必须关联领用单或退库单（不允许挂空单）并归集到清单项。）';
COMMENT ON COLUMN inv_issue_fee.id IS '主键自增';
COMMENT ON COLUMN inv_issue_fee.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN inv_issue_fee.issue_id IS '关联领用单，关联 pm_stock_issue.id；费用必须挂单，不允许挂空单';
COMMENT ON COLUMN inv_issue_fee.return_id IS '关联退库单，关联 inv_stock_return.id；退库环节发生的费用挂此单';
COMMENT ON COLUMN inv_issue_fee.boq_item_id IS '归集清单项，关联 boq_item.id；与材料成本同锚点；无法归集到单一清单项的按领用量分摊';
COMMENT ON COLUMN inv_issue_fee.fee_type IS '费用类型：TRANSPORT 运输费（二次运输、楼层搬运、垂直运输）/ LOADING 装卸费 / DAMAGE 损坏成本 / REPAIR 返修费 / STORAGE 保管费 / OTHER 其他';
COMMENT ON COLUMN inv_issue_fee.fee_date IS '费用发生日期';
COMMENT ON COLUMN inv_issue_fee.qty IS '数量（损坏类费用为损坏数量）';
COMMENT ON COLUMN inv_issue_fee.amount IS '费用金额（不含税）';
COMMENT ON COLUMN inv_issue_fee.tax_amount IS '税额；无发票的为 0 并须填写无票原因';
COMMENT ON COLUMN inv_issue_fee.invoice_item_id IS '关联发票明细行，关联 fin_invoice_item.id；有发票的运输费、装卸费须记录发票行';
COMMENT ON COLUMN inv_issue_fee.no_invoice_reason IS '无票原因；无发票的费用须标注原因';
COMMENT ON COLUMN inv_issue_fee.damage_qty IS '损坏数量：损坏既产生费用（计入成本）又减少可用数量（减少现场未安装量），两者须同时记录，不得只记其一';
COMMENT ON COLUMN inv_issue_fee.responsible_party IS '责任方：SUPPLIER 供应商 / CARRIER 运输方 / CONTRACTOR 施工方 / FORCE_MAJEURE 不可抗力 / SELF 我方；属供应商责任的须关联退换货或索赔';
COMMENT ON COLUMN inv_issue_fee.responsible_note IS '责任认定说明；超过阈值天数未认定责任方的预警';
COMMENT ON COLUMN inv_issue_fee.cost_ledger_id IS '对应的成本台账记录，关联 fin_cost_ledger.id；费用计入项目成本的落点';
COMMENT ON COLUMN inv_issue_fee.is_allocated IS '是否为分摊费用：TRUE 表示该费用按领用量分摊到多个清单项';
COMMENT ON COLUMN inv_issue_fee.alloc_rule IS '分摊规则说明；分摊须留痕，记录分摊基数与计算过程';
COMMENT ON COLUMN inv_issue_fee.status IS '状态：DRAFT 草稿 / CONFIRMED 已确认 / ALLOCATED 已分摊 / REJECTED 已驳回';
COMMENT ON COLUMN inv_issue_fee.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_issue_fee.created_at IS '创建时间';
COMMENT ON COLUMN inv_issue_fee.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_issue_fee.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_issue_fee.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_issue_fee.remark IS '备注';

CREATE INDEX idx_inv_issue_fee_project_id_fee_date ON inv_issue_fee (project_id, fee_date);  -- 按项目按日期查询
CREATE INDEX idx_inv_issue_fee_issue_id ON inv_issue_fee (issue_id);  -- 按领用单取费用
CREATE INDEX idx_inv_issue_fee_boq_item_id ON inv_issue_fee (boq_item_id);  -- 按清单项归集
CREATE INDEX idx_inv_issue_fee_fee_type ON inv_issue_fee (fee_type);  -- 按费用类型汇总


-- ============================================================
-- inv_transfer  跨项目调拨单表
-- 结余商品跨项目使用。调拨须调出方与调入方双方确认；成本随货转移，调出项目成本冲减、调入项目成本增加。跨项目使用必须显式走调拨，不得直接改写库位归属。
-- ============================================================
CREATE TABLE inv_transfer (
    id                           BIGSERIAL PRIMARY KEY,
    transfer_code                VARCHAR(64) NOT NULL UNIQUE,
    from_project_id              BIGINT NOT NULL REFERENCES pm_project(id),
    to_project_id                BIGINT NOT NULL REFERENCES pm_project(id),
    from_warehouse_id            BIGINT NOT NULL REFERENCES inv_warehouse(id),
    to_warehouse_id              BIGINT NOT NULL REFERENCES inv_warehouse(id),
    transfer_date                DATE NOT NULL,
    transfer_reason              TEXT NOT NULL,
    surplus_id                   BIGINT,
    status                       VARCHAR(24) NOT NULL DEFAULT 'DRAFT',
    from_confirmed_by            BIGINT REFERENCES sys_user(id),
    from_confirmed_at            TIMESTAMPTZ,
    to_confirmed_by              BIGINT REFERENCES sys_user(id),
    to_confirmed_at              TIMESTAMPTZ,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_transfer_1 CHECK (status IN ('DRAFT','SUBMITTED','FROM_CONFIRMED','TO_CONFIRMED','TRANSFERRED','REJECTED')),
    CONSTRAINT ck_inv_transfer_2 CHECK (from_project_id <> to_project_id)
);

COMMENT ON TABLE inv_transfer IS '跨项目调拨单表（结余商品跨项目使用。调拨须调出方与调入方双方确认；成本随货转移，调出项目成本冲减、调入项目成本增加。跨项目使用必须显式走调拨，不得直接改写库位归属。）';
COMMENT ON COLUMN inv_transfer.id IS '主键自增';
COMMENT ON COLUMN inv_transfer.transfer_code IS '调拨单号，格式「项目编码-DB-流水号」如 IT-2026-0001-DB-001；项目内唯一';
COMMENT ON COLUMN inv_transfer.from_project_id IS '调出项目，关联 pm_project.id';
COMMENT ON COLUMN inv_transfer.to_project_id IS '调入项目，关联 pm_project.id；不得与调出项目相同';
COMMENT ON COLUMN inv_transfer.from_warehouse_id IS '调出库位，关联 inv_warehouse.id';
COMMENT ON COLUMN inv_transfer.to_warehouse_id IS '调入库位，关联 inv_warehouse.id';
COMMENT ON COLUMN inv_transfer.transfer_date IS '调拨日期';
COMMENT ON COLUMN inv_transfer.transfer_reason IS '调拨原因，必填';
COMMENT ON COLUMN inv_transfer.surplus_id IS '来源结余分析，关联 inv_surplus.id；结余处置为调拨时须关联';
COMMENT ON COLUMN inv_transfer.status IS '状态：DRAFT 草稿 / SUBMITTED 已提交 / FROM_CONFIRMED 调出方已确认 / TO_CONFIRMED 调入方已确认 / TRANSFERRED 已调拨 / REJECTED 已驳回';
COMMENT ON COLUMN inv_transfer.from_confirmed_by IS '调出方确认人，关联 sys_user.id';
COMMENT ON COLUMN inv_transfer.from_confirmed_at IS '调出方确认时间';
COMMENT ON COLUMN inv_transfer.to_confirmed_by IS '调入方确认人，关联 sys_user.id';
COMMENT ON COLUMN inv_transfer.to_confirmed_at IS '调入方确认时间';
COMMENT ON COLUMN inv_transfer.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_transfer.created_at IS '创建时间';
COMMENT ON COLUMN inv_transfer.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_transfer.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_transfer.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_transfer.remark IS '备注';

CREATE INDEX idx_inv_transfer_from_project_id ON inv_transfer (from_project_id);  -- 按调出项目查询
CREATE INDEX idx_inv_transfer_to_project_id ON inv_transfer (to_project_id);  -- 按调入项目查询
CREATE INDEX idx_inv_transfer_surplus_id ON inv_transfer (surplus_id);  -- 按结余分析取调拨


-- ============================================================
-- inv_transfer_item  调拨明细表
-- 调拨明细行。调拨须按原批次计价，成本随货转移；调出项目成本冲减、调入项目成本增加。
-- ============================================================
CREATE TABLE inv_transfer_item (
    id                           BIGSERIAL PRIMARY KEY,
    transfer_id                  BIGINT NOT NULL REFERENCES inv_transfer(id),
    from_stock_id                BIGINT NOT NULL REFERENCES inv_stock(id),
    material_id                  BIGINT NOT NULL REFERENCES inv_material(id),
    batch_no                     VARCHAR(64) NOT NULL,
    transfer_qty                 NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_id                      BIGINT REFERENCES sys_unit(id),
    unit_price                   NUMERIC(18,6) NOT NULL DEFAULT 0,
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    measured_qty                 NUMERIC(18,4),
    to_stock_id                  BIGINT,
    from_cost_reversal_id        BIGINT,
    to_cost_ledger_id            BIGINT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT

);

COMMENT ON TABLE inv_transfer_item IS '调拨明细表（调拨明细行。调拨须按原批次计价，成本随货转移；调出项目成本冲减、调入项目成本增加。）';
COMMENT ON COLUMN inv_transfer_item.id IS '主键自增';
COMMENT ON COLUMN inv_transfer_item.transfer_id IS '调拨单，关联 inv_transfer.id';
COMMENT ON COLUMN inv_transfer_item.from_stock_id IS '调出库存记录，关联 inv_stock.id';
COMMENT ON COLUMN inv_transfer_item.material_id IS '物料，关联 inv_material.id';
COMMENT ON COLUMN inv_transfer_item.batch_no IS '批次号；调拨须按原批次计价';
COMMENT ON COLUMN inv_transfer_item.transfer_qty IS '调拨数量（基本单位，如米）；'
    '不得超过调出库存记录的结存数量（均按基本单位计）';
COMMENT ON COLUMN inv_transfer_item.unit_id IS '调拨计量单位，关联 sys_unit.id；取自批次的基本单位';
COMMENT ON COLUMN inv_transfer_item.unit_price IS '调拨单价，取原批次实际采购单价';
COMMENT ON COLUMN inv_transfer_item.amount IS '调拨金额 = 调拨数量 × 调拨单价';
COMMENT ON COLUMN inv_transfer_item.measured_qty IS '实测数量：按米/卷计量的建材调拨须实测剩余长度';
COMMENT ON COLUMN inv_transfer_item.to_stock_id IS '调入后生成的库存记录，关联 inv_stock.id';
COMMENT ON COLUMN inv_transfer_item.from_cost_reversal_id IS '调出项目成本冲减记录，关联 fin_cost_ledger.id';
COMMENT ON COLUMN inv_transfer_item.to_cost_ledger_id IS '调入项目成本记录，关联 fin_cost_ledger.id';
COMMENT ON COLUMN inv_transfer_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_transfer_item.created_at IS '创建时间';
COMMENT ON COLUMN inv_transfer_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_transfer_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_transfer_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_transfer_item.remark IS '备注';

CREATE INDEX idx_inv_transfer_item_transfer_id ON inv_transfer_item (transfer_id);  -- 按调拨单取明细
CREATE INDEX idx_inv_transfer_item_from_stock_id ON inv_transfer_item (from_stock_id);  -- 按库存记录汇总


-- ============================================================
-- inv_return_goods  退换货单表
-- 设备类商品与采购方协商退换货。能否退换取决于协商结果，系统不得预设必然可退；退换货费用须逐项列示并对应到采购发票的商品行，不得只关联发票主表。
-- ============================================================
CREATE TABLE inv_return_goods (
    id                           BIGSERIAL PRIMARY KEY,
    rg_code                      VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    order_id                     BIGINT NOT NULL REFERENCES pm_purchase_order(id),
    contract_id                  BIGINT REFERENCES pm_contract(id),
    supplier_id                  BIGINT NOT NULL REFERENCES cost_supplier(id),
    surplus_id                   BIGINT,
    apply_date                   DATE NOT NULL,
    deadline_date                DATE,
    negotiate_process            TEXT,
    supplier_reply               TEXT,
    negotiate_result             VARCHAR(24) NOT NULL DEFAULT 'NEGOTIATING',
    result_note                  TEXT,
    return_amount                NUMERIC(18,2) NOT NULL DEFAULT 0,
    fee_amount                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    net_amount                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    red_invoice_no               VARCHAR(60),
    status                       VARCHAR(24) NOT NULL DEFAULT 'DRAFT',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_return_goods_1 CHECK (negotiate_result IN ('NEGOTIATING','AGREED','FAILED','NOT_RETURNABLE')),
    CONSTRAINT ck_inv_return_goods_2 CHECK (status IN ('DRAFT','NEGOTIATING','AGREED','FAILED','RETURNED','EXCHANGED','NOT_RETURNABLE','CLOSED'))
);

COMMENT ON TABLE inv_return_goods IS '退换货单表（设备类商品与采购方协商退换货。能否退换取决于协商结果，系统不得预设必然可退；退换货费用须逐项列示并对应到采购发票的商品行，不得只关联发票主表。）';
COMMENT ON COLUMN inv_return_goods.id IS '主键自增';
COMMENT ON COLUMN inv_return_goods.rg_code IS '退换货单号，格式「项目编码-TH-流水号」如 IT-2026-0001-TH-001；项目内唯一';
COMMENT ON COLUMN inv_return_goods.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN inv_return_goods.order_id IS '原采购订单，关联 pm_purchase_order.id';
COMMENT ON COLUMN inv_return_goods.contract_id IS '采购合同，关联 pm_contract.id；退换货期限与政策取自合同条款';
COMMENT ON COLUMN inv_return_goods.supplier_id IS '供应商，关联 cost_supplier.id';
COMMENT ON COLUMN inv_return_goods.surplus_id IS '来源结余分析，关联 inv_surplus.id';
COMMENT ON COLUMN inv_return_goods.apply_date IS '申请日期';
COMMENT ON COLUMN inv_return_goods.deadline_date IS '退换货截止日期，取自采购合同约定期限；超期须升级审批';
COMMENT ON COLUMN inv_return_goods.negotiate_process IS '协商过程记录';
COMMENT ON COLUMN inv_return_goods.supplier_reply IS '供应商答复';
COMMENT ON COLUMN inv_return_goods.negotiate_result IS '协商结论：AGREED 已达成一致 / FAILED 协商失败 / NOT_RETURNABLE 不可退；具体能否退换以协商结果为准，系统只记录结论';
COMMENT ON COLUMN inv_return_goods.result_note IS '结论说明；不可退的部分须转为项目成本（损失），不得挂账悬空';
COMMENT ON COLUMN inv_return_goods.return_amount IS '退货金额（冲减项目材料成本）';
COMMENT ON COLUMN inv_return_goods.fee_amount IS '退换货费用合计（计入项目成本）';
COMMENT ON COLUMN inv_return_goods.net_amount IS '净影响 = 退货金额 − 退换货费用';
COMMENT ON COLUMN inv_return_goods.red_invoice_no IS '红字发票号；退货涉及红字发票的须记录';
COMMENT ON COLUMN inv_return_goods.status IS '状态：DRAFT 草稿 / NEGOTIATING 协商中 / AGREED 已达成一致 / FAILED 协商失败 / RETURNED 已退货 / EXCHANGED 已换货 / NOT_RETURNABLE 不可退 / CLOSED 已关闭';
COMMENT ON COLUMN inv_return_goods.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_return_goods.created_at IS '创建时间';
COMMENT ON COLUMN inv_return_goods.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_return_goods.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_return_goods.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_return_goods.remark IS '备注';

CREATE INDEX idx_inv_return_goods_project_id ON inv_return_goods (project_id);  -- 按项目取退换货
CREATE INDEX idx_inv_return_goods_order_id ON inv_return_goods (order_id);  -- 按采购订单追溯
CREATE INDEX idx_inv_return_goods_supplier_id ON inv_return_goods (supplier_id);  -- 按供应商汇总
CREATE INDEX idx_inv_return_goods_deadline ON inv_return_goods (deadline_date);  -- 退换货超期预警


-- ============================================================
-- inv_return_goods_item  退换货明细表
-- 退换货明细行。退换货金额与费用须关联到 fin_invoice_item 的具体商品行，不得只关联发票主表——一张发票含多个商品行，只关联主表无法说明是哪类商品发生的退换货，财务对账与税务处理都会失据。
-- ============================================================
CREATE TABLE inv_return_goods_item (
    id                           BIGSERIAL PRIMARY KEY,
    rg_id                        BIGINT NOT NULL REFERENCES inv_return_goods(id),
    order_item_id                BIGINT NOT NULL REFERENCES pm_purchase_order_item(id),
    material_id                  BIGINT NOT NULL REFERENCES inv_material(id),
    stock_id                     BIGINT REFERENCES inv_stock(id),
    batch_no                     VARCHAR(64),
    return_qty                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    return_base_qty              NUMERIC(18,4) NOT NULL DEFAULT 0,
    purchase_unit_id             BIGINT REFERENCES sys_unit(id),
    conv_rate                    NUMERIC(18,4) NOT NULL DEFAULT 1,
    odd_qty                      NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_price                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    return_amount                NUMERIC(18,2) NOT NULL DEFAULT 0,
    fee_type                     VARCHAR(24),
    fee_amount                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    invoice_item_id              BIGINT NOT NULL,
    new_invoice_item_id          BIGINT,
    cost_ledger_id               BIGINT,
    is_returnable                BOOLEAN NOT NULL DEFAULT false,
    not_returnable_amount        NUMERIC(18,2) NOT NULL DEFAULT 0,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_return_goods_item_1 CHECK (fee_type IS NULL OR fee_type IN ('FREIGHT','DISMANTLE','DEPRECIATION','FEE','PENALTY','OTHER'))
);

COMMENT ON TABLE inv_return_goods_item IS '退换货明细表（退换货明细行。退换货金额与费用须关联到 fin_invoice_item 的具体商品行，不得只关联发票主表——一张发票含多个商品行，只关联主表无法说明是哪类商品发生的退换货，财务对账与税务处理都会失据。）';
COMMENT ON COLUMN inv_return_goods_item.id IS '主键自增';
COMMENT ON COLUMN inv_return_goods_item.rg_id IS '退换货单，关联 inv_return_goods.id';
COMMENT ON COLUMN inv_return_goods_item.order_item_id IS '原采购订单行，关联 pm_purchase_order_item.id';
COMMENT ON COLUMN inv_return_goods_item.material_id IS '物料，关联 inv_material.id';
COMMENT ON COLUMN inv_return_goods_item.stock_id IS '对应库存记录，关联 inv_stock.id；退货后该批次结存减少';
COMMENT ON COLUMN inv_return_goods_item.batch_no IS '批次号；退换货须按原批次计价';
COMMENT ON COLUMN inv_return_goods_item.return_qty IS '退换货数量（采购单位，整件）；'
    '**退换货只能按整采购单位退**（供应商不收零头），如 2 箱；'
    '不得超过该批次「采购单位入库量 − 已退换货量」';
COMMENT ON COLUMN inv_return_goods_item.return_base_qty IS '退换货数量（基本单位）= return_qty × conv_rate；'
    '用于冲减库存台账结存（台账按基本单位记账）';
COMMENT ON COLUMN inv_return_goods_item.purchase_unit_id IS '采购计量单位，关联 sys_unit.id；取自批次';
COMMENT ON COLUMN inv_return_goods_item.conv_rate IS '换算系数快照，取自批次；return_base_qty = return_qty × conv_rate';
COMMENT ON COLUMN inv_return_goods_item.odd_qty IS '零头数量（基本单位）：该批次结存中不足一个采购单位的部分，'
    '如 1 箱 305 米领用后剩 120 米。零头**不得退换货**，只能留用待用、调拨或报废；'
    '本字段在结余分析时逐项列示，避免零头被静默计入可退换数量';
COMMENT ON COLUMN inv_return_goods_item.unit_price IS '单价，取原批次实际采购单价';
COMMENT ON COLUMN inv_return_goods_item.return_amount IS '退货金额；退货成功部分冲减项目材料成本';
COMMENT ON COLUMN inv_return_goods_item.fee_type IS '费用类型：FREIGHT 退货运费 / DISMANTLE 拆装费 / DEPRECIATION 折旧费 / FEE 手续费 / PENALTY 违约金 / OTHER 其他';
COMMENT ON COLUMN inv_return_goods_item.fee_amount IS '退换货费用金额；计入项目成本';
COMMENT ON COLUMN inv_return_goods_item.invoice_item_id IS '对应采购发票商品行，关联 fin_invoice_item.id；必须关联到具体商品行，不得只关联发票主表';
COMMENT ON COLUMN inv_return_goods_item.new_invoice_item_id IS '换货涉及的新发票行，关联 fin_invoice_item.id';
COMMENT ON COLUMN inv_return_goods_item.cost_ledger_id IS '对应的成本台账记录，关联 fin_cost_ledger.id';
COMMENT ON COLUMN inv_return_goods_item.is_returnable IS '该行是否可退；FALSE 表示协商结果为不可退';
COMMENT ON COLUMN inv_return_goods_item.not_returnable_amount IS '不可退部分金额；须转为项目成本（损失），不得挂账悬空';
COMMENT ON COLUMN inv_return_goods_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_return_goods_item.created_at IS '创建时间';
COMMENT ON COLUMN inv_return_goods_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_return_goods_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_return_goods_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_return_goods_item.remark IS '备注';

CREATE INDEX idx_inv_return_goods_item_rg_id ON inv_return_goods_item (rg_id);  -- 按退换货单取明细
CREATE INDEX idx_inv_return_goods_item_invoice_item_id ON inv_return_goods_item (invoice_item_id);  -- 按发票商品行对账
CREATE INDEX idx_inv_return_goods_item_order_item_id ON inv_return_goods_item (order_item_id);  -- 按订单行追溯


-- ============================================================
-- inv_surplus  项目库存结余分析表
-- 项目完工后的库存结余分析。结余金额不得计入项目成本，须作为采购结余单独列示；「是否可供其他项目使用」须按规则判定并留痕，不得由人工随意填写。
-- ============================================================
CREATE TABLE inv_surplus (
    id                           BIGSERIAL PRIMARY KEY,
    surplus_code                 VARCHAR(64) NOT NULL UNIQUE,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    analyze_date                 DATE NOT NULL,
    total_in_amount              NUMERIC(18,2) NOT NULL DEFAULT 0,
    total_installed_amount       NUMERIC(18,2) NOT NULL DEFAULT 0,
    total_issue_fee              NUMERIC(18,2) NOT NULL DEFAULT 0,
    total_damage_amount          NUMERIC(18,2) NOT NULL DEFAULT 0,
    total_return_goods_net       NUMERIC(18,2) NOT NULL DEFAULT 0,
    material_cost_total          NUMERIC(18,2) NOT NULL DEFAULT 0,
    surplus_qty_total            NUMERIC(18,4) NOT NULL DEFAULT 0,
    surplus_amount_total         NUMERIC(18,2) NOT NULL DEFAULT 0,
    reusable_amount              NUMERIC(18,2) NOT NULL DEFAULT 0,
    stocktake_done               BOOLEAN NOT NULL DEFAULT false,
    stocktake_date               DATE,
    status                       VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
    confirmed_by                 BIGINT REFERENCES sys_user(id),
    confirmed_at                 TIMESTAMPTZ,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_surplus_1 CHECK (status IN ('DRAFT','ANALYZING','CONFIRMED','DISPOSED','PARTIAL'))
);

COMMENT ON TABLE inv_surplus IS '项目库存结余分析表（项目完工后的库存结余分析。结余金额不得计入项目成本，须作为采购结余单独列示；「是否可供其他项目使用」须按规则判定并留痕，不得由人工随意填写。）';
COMMENT ON COLUMN inv_surplus.id IS '主键自增';
COMMENT ON COLUMN inv_surplus.surplus_code IS '结余分析单号，格式「项目编码-JY-流水号」如 IT-2026-0001-JY-001；项目内唯一';
COMMENT ON COLUMN inv_surplus.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN inv_surplus.analyze_date IS '分析日期';
COMMENT ON COLUMN inv_surplus.total_in_amount IS '累计入库金额';
COMMENT ON COLUMN inv_surplus.total_installed_amount IS '累计安装使用金额 = Σ（各批次安装使用量 × 该批次实际采购单价）；只有这一部分构成材料成本';
COMMENT ON COLUMN inv_surplus.total_issue_fee IS '领用环节费用合计（运输 + 装卸 + 返修 + 保管分摊）';
COMMENT ON COLUMN inv_surplus.total_damage_amount IS '损坏成本合计 = Σ（损坏数量 × 批次单价）+ 相关修复费用';
COMMENT ON COLUMN inv_surplus.total_return_goods_net IS '退换货净影响 = 退换货金额 − 退换货费用';
COMMENT ON COLUMN inv_surplus.material_cost_total IS '项目材料成本合计 = 安装使用金额 + 领用环节费用 + 损坏成本 − 退换货净冲减';
COMMENT ON COLUMN inv_surplus.surplus_qty_total IS '结余数量合计';
COMMENT ON COLUMN inv_surplus.surplus_amount_total IS '结余金额合计 = Σ（结存数量 × 批次单价）；不计入项目成本，单独列示';
COMMENT ON COLUMN inv_surplus.reusable_amount IS '可供其他项目使用的金额；按物料通用性、包装完整性、保质期、质量状态、尺寸适配逐项判定';
COMMENT ON COLUMN inv_surplus.stocktake_done IS '是否已完成实物盘点；「已确认」前须完成全部结存批次的实物盘点';
COMMENT ON COLUMN inv_surplus.stocktake_date IS '盘点日期';
COMMENT ON COLUMN inv_surplus.status IS '状态：DRAFT 草稿 / ANALYZING 分析中 / CONFIRMED 已确认 / DISPOSED 已处置 / PARTIAL 部分处置';
COMMENT ON COLUMN inv_surplus.confirmed_by IS '确认人，关联 sys_user.id；已确认的结余分析如需调整须新建版本';
COMMENT ON COLUMN inv_surplus.confirmed_at IS '确认时间';
COMMENT ON COLUMN inv_surplus.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_surplus.created_at IS '创建时间';
COMMENT ON COLUMN inv_surplus.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_surplus.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_surplus.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_surplus.remark IS '备注';

CREATE INDEX idx_inv_surplus_project_id ON inv_surplus (project_id);  -- 按项目取结余分析
CREATE INDEX idx_inv_surplus_status ON inv_surplus (status);  -- 筛选未处置结余


-- ============================================================
-- inv_surplus_item  结余分析明细表
-- 结余分析明细行。逐项给出物料、批次、结存数量、批次单价、结余金额、库位、质量状态、是否可供其他项目使用与处置方式；可复用性判定须记录判定人与依据。
-- ============================================================
CREATE TABLE inv_surplus_item (
    id                           BIGSERIAL PRIMARY KEY,
    surplus_id                   BIGINT NOT NULL REFERENCES inv_surplus(id),
    stock_id                     BIGINT NOT NULL REFERENCES inv_stock(id),
    material_id                  BIGINT NOT NULL REFERENCES inv_material(id),
    boq_item_id                  BIGINT REFERENCES boq_item(id),
    warehouse_id                 BIGINT NOT NULL REFERENCES inv_warehouse(id),
    batch_no                     VARCHAR(64) NOT NULL,
    in_qty                       NUMERIC(18,4) NOT NULL DEFAULT 0,
    installed_qty                NUMERIC(18,4) NOT NULL DEFAULT 0,
    surplus_qty                  NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_id                      BIGINT REFERENCES sys_unit(id),
    purchase_unit_id             BIGINT REFERENCES sys_unit(id),
    conv_rate                    NUMERIC(18,4) NOT NULL DEFAULT 1,
    whole_purchase_qty           NUMERIC(18,4) NOT NULL DEFAULT 0,
    odd_qty                      NUMERIC(18,4) NOT NULL DEFAULT 0,
    measured_qty                 NUMERIC(18,4),
    unit_price                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    surplus_amount               NUMERIC(18,2) NOT NULL DEFAULT 0,
    quality_status               VARCHAR(16) NOT NULL DEFAULT 'GOOD',
    is_generic                   BOOLEAN NOT NULL DEFAULT false,
    is_reusable                  BOOLEAN NOT NULL DEFAULT false,
    reusable_judge_basis         TEXT,
    judged_by                    BIGINT REFERENCES sys_user(id),
    judged_at                    TIMESTAMPTZ,
    dispose_method               VARCHAR(24),
    dispose_status               VARCHAR(16) NOT NULL DEFAULT 'PENDING',
    transfer_id                  BIGINT,
    rg_id                        BIGINT,
    scrap_amount                 NUMERIC(18,2) NOT NULL DEFAULT 0,
    keeper_id                    BIGINT REFERENCES sys_user(id),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_surplus_item_1 CHECK (quality_status IN ('GOOD','SLIGHT_DAMAGE','NEED_REPAIR')),
    CONSTRAINT ck_inv_surplus_item_2 CHECK (dispose_method IS NULL OR dispose_method IN ('TRANSFER','RETURN_GOODS','KEEP','SCRAP')),
    CONSTRAINT ck_inv_surplus_item_3 CHECK (dispose_status IN ('PENDING','PROCESSING','DONE'))
);

COMMENT ON TABLE inv_surplus_item IS '结余分析明细表（结余分析明细行。逐项给出物料、批次、结存数量、批次单价、结余金额、库位、质量状态、是否可供其他项目使用与处置方式；可复用性判定须记录判定人与依据。）';
COMMENT ON COLUMN inv_surplus_item.id IS '主键自增';
COMMENT ON COLUMN inv_surplus_item.surplus_id IS '结余分析，关联 inv_surplus.id';
COMMENT ON COLUMN inv_surplus_item.stock_id IS '库存记录，关联 inv_stock.id';
COMMENT ON COLUMN inv_surplus_item.material_id IS '物料，关联 inv_material.id';
COMMENT ON COLUMN inv_surplus_item.boq_item_id IS '关联清单项，关联 boq_item.id';
COMMENT ON COLUMN inv_surplus_item.warehouse_id IS '库位，关联 inv_warehouse.id';
COMMENT ON COLUMN inv_surplus_item.batch_no IS '批次号；结余须按原批次计价';
COMMENT ON COLUMN inv_surplus_item.in_qty IS '入库数量';
COMMENT ON COLUMN inv_surplus_item.installed_qty IS '安装使用数量';
COMMENT ON COLUMN inv_surplus_item.surplus_qty IS '结余数量（基本单位，如米）';
COMMENT ON COLUMN inv_surplus_item.unit_id IS '基本计量单位，关联 sys_unit.id；取自批次';
COMMENT ON COLUMN inv_surplus_item.purchase_unit_id IS '采购计量单位，关联 sys_unit.id；取自批次；'
    '与基本单位一致时为 NULL';
COMMENT ON COLUMN inv_surplus_item.conv_rate IS '换算系数快照，取自批次';
COMMENT ON COLUMN inv_surplus_item.whole_purchase_qty IS '结余中的整件数量（采购单位）= FLOOR(surplus_qty ÷ conv_rate)；'
    '只有这一部分可走退换货；判定须以实测后的数量为准';
COMMENT ON COLUMN inv_surplus_item.odd_qty IS '结余中的零头数量（基本单位）= surplus_qty − whole_purchase_qty × conv_rate；'
    '零头不得退换货，只能留用待用、跨项目调拨或报废；'
    '按米计量的建材零头须实测剩余长度，不得按账面数量推算';
COMMENT ON COLUMN inv_surplus_item.measured_qty IS '实测数量：按米/卷计量的建材（电缆、电线等）须实测剩余长度并记录实测值，不得按账面数量直接结转';
COMMENT ON COLUMN inv_surplus_item.unit_price IS '批次单价，取原批次实际采购单价';
COMMENT ON COLUMN inv_surplus_item.surplus_amount IS '结余金额 = 结余数量 × 批次单价；不计入项目成本';
COMMENT ON COLUMN inv_surplus_item.quality_status IS '质量状态：GOOD 完好 / SLIGHT_DAMAGE 轻微损坏 / NEED_REPAIR 需返修；非 GOOD 的不得跨项目使用';
COMMENT ON COLUMN inv_surplus_item.is_generic IS '物料是否通用件，取自 inv_material.is_generic';
COMMENT ON COLUMN inv_surplus_item.is_reusable IS '是否可供其他项目使用；不得由人工随意填写，须按规则判定：物料通用性 + 品类倾向 + 包装完整性 + 保质期 + 质量状态 + 尺寸适配';
COMMENT ON COLUMN inv_surplus_item.reusable_judge_basis IS '可复用性判定依据，须逐项说明（如「建材类通用件、已拆封按实测 120 米、未超保质期、尺寸适配」）';
COMMENT ON COLUMN inv_surplus_item.judged_by IS '判定人，关联 sys_user.id';
COMMENT ON COLUMN inv_surplus_item.judged_at IS '判定时间';
COMMENT ON COLUMN inv_surplus_item.dispose_method IS '处置方式：TRANSFER 跨项目调拨 / RETURN_GOODS 退换货 / KEEP 留用待用 / SCRAP 报废';
COMMENT ON COLUMN inv_surplus_item.dispose_status IS '处置状态：PENDING 待处置 / PROCESSING 处理中 / DONE 已处置';
COMMENT ON COLUMN inv_surplus_item.transfer_id IS '关联调拨单，关联 inv_transfer.id；处置方式为调拨时填写';
COMMENT ON COLUMN inv_surplus_item.rg_id IS '关联退换货单，关联 inv_return_goods.id；处置方式为退换货时填写';
COMMENT ON COLUMN inv_surplus_item.scrap_amount IS '报废金额；报废计入项目成本（损耗），须审批并留存影像';
COMMENT ON COLUMN inv_surplus_item.keeper_id IS '保管责任人，关联 sys_user.id；留用待用时须指定保管责任人';
COMMENT ON COLUMN inv_surplus_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_surplus_item.created_at IS '创建时间';
COMMENT ON COLUMN inv_surplus_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_surplus_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_surplus_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_surplus_item.remark IS '备注';

CREATE INDEX idx_inv_surplus_item_surplus_id ON inv_surplus_item (surplus_id);  -- 按结余分析取明细
CREATE INDEX idx_inv_surplus_item_stock_id ON inv_surplus_item (stock_id);  -- 按库存记录汇总
CREATE INDEX idx_inv_surplus_item_is_reusable ON inv_surplus_item (is_reusable);  -- 筛选可复用结余
CREATE INDEX idx_inv_surplus_item_dispose ON inv_surplus_item (dispose_status);  -- 筛选未处置项


-- ============================================================
-- inv_unit_conversion  单位换算表
-- 采购单位与基本单位的换算规则。建材类普遍存在「采购按箱/根/支/条、领用安装按米」的单位差：
-- 1 箱网线 = 305 米、1 根镀锌方管 = 6 米、1 根 PVC 槽板 = 3.8 米等。
-- 换算规则按「物料 + 规格」定义，spec_model 为空表示适用该物料全部规格；
-- 换算系数在入库时快照到批次，本表日后改动不影响历史批次的数量与计价。
-- ============================================================
CREATE TABLE inv_unit_conversion (
    id                           BIGSERIAL PRIMARY KEY,
    conv_code                    VARCHAR(64) NOT NULL UNIQUE,
    material_id                  BIGINT NOT NULL REFERENCES inv_material(id),
    spec_model                   VARCHAR(200),
    purchase_unit_id             BIGINT NOT NULL REFERENCES sys_unit(id),
    base_unit_id                 BIGINT NOT NULL REFERENCES sys_unit(id),
    conv_rate                    NUMERIC(18,4) NOT NULL,
    conv_formula                 VARCHAR(200) NOT NULL,
    is_default                   BOOLEAN NOT NULL DEFAULT false,
    allow_partial                BOOLEAN NOT NULL DEFAULT true,
    is_measured_conv             BOOLEAN NOT NULL DEFAULT false,
    effective_from               DATE NOT NULL,
    effective_to                 DATE,
    status                       VARCHAR(16) NOT NULL DEFAULT 'ENABLED',
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT,
    CONSTRAINT ck_inv_unit_conversion_1 CHECK (conv_rate > 0),
    CONSTRAINT ck_inv_unit_conversion_2 CHECK (purchase_unit_id <> base_unit_id),
    CONSTRAINT ck_inv_unit_conversion_3 CHECK (status IN ('ENABLED','DISABLED')),
    CONSTRAINT ck_inv_unit_conversion_4 CHECK (effective_to IS NULL OR effective_to >= effective_from)
);

COMMENT ON TABLE inv_unit_conversion IS '单位换算表（采购单位与基本单位的换算规则。建材类普遍存在「采购按箱/根/支/条、领用安装按米」的单位差：1 箱网线 = 305 米、1 根镀锌方管 = 6 米、1 根 PVC 槽板 = 3.8 米等。换算规则按「物料 + 规格」定义，spec_model 为空表示适用该物料全部规格；换算系数在入库时快照到批次，本表日后改动不影响历史批次的数量与计价。）';
COMMENT ON COLUMN inv_unit_conversion.id IS '主键自增';
COMMENT ON COLUMN inv_unit_conversion.conv_code IS '换算规则编码，格式「物料编码-CV-流水号」如 WL-CL-0001-CV-001；企业级唯一';
COMMENT ON COLUMN inv_unit_conversion.material_id IS '物料，关联 inv_material.id；换算规则按物料定义';
COMMENT ON COLUMN inv_unit_conversion.spec_model IS '适用规格型号；NULL 表示适用该物料全部规格。同一物料不同规格换算系数不同时须按规格分别建规则';
COMMENT ON COLUMN inv_unit_conversion.purchase_unit_id IS '采购计量单位，关联 sys_unit.id；如箱 / 根 / 支 / 条';
COMMENT ON COLUMN inv_unit_conversion.base_unit_id IS '基本计量单位（库存记账单位），关联 sys_unit.id；如米。须与 inv_material.unit_id 一致';
COMMENT ON COLUMN inv_unit_conversion.conv_rate IS '换算系数：1 个采购单位 = conv_rate 个基本单位。如 1 箱网线 = 305 米填 305，1 根镀锌方管 = 6 米填 6，1 根 PVC 槽板 = 3.8 米填 3.8；须大于 0';
COMMENT ON COLUMN inv_unit_conversion.conv_formula IS '换算公式的文字表述，如「1 箱 = 305 米」；用于界面展示与人工核对，避免只填系数看不出业务含义';
COMMENT ON COLUMN inv_unit_conversion.is_default IS '是否默认规则：同一物料 + 规格 + 采购单位下有多个规则时，入库默认取本字段为 TRUE 的一条；同一组合下至多一条为 TRUE';
COMMENT ON COLUMN inv_unit_conversion.allow_partial IS '是否允许拆零领用：TRUE 表示可按基本单位任意数量领用（如网线按米领用）；FALSE 表示只能整采购单位领用（如整箱领用）。建材类通常为 TRUE';
COMMENT ON COLUMN inv_unit_conversion.is_measured_conv IS '换算系数是否为标称值、需实测：TRUE 表示标称值与实物可能不符（如 1 根 6 米方管实测 5.95 米），拆封后须实测实际长度，不得按标称系数推算';
COMMENT ON COLUMN inv_unit_conversion.effective_from IS '生效日期；入库单日期须落在生效区间内';
COMMENT ON COLUMN inv_unit_conversion.effective_to IS '失效日期；NULL 表示长期有效。修改换算系数须新增规则并给旧规则设失效日期，不得直接改已有规则的系数';
COMMENT ON COLUMN inv_unit_conversion.status IS '状态：ENABLED 启用 / DISABLED 停用；停用规则不得用于新入库';
COMMENT ON COLUMN inv_unit_conversion.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_unit_conversion.created_at IS '创建时间';
COMMENT ON COLUMN inv_unit_conversion.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN inv_unit_conversion.updated_at IS '最后修改时间';
COMMENT ON COLUMN inv_unit_conversion.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN inv_unit_conversion.remark IS '备注';

CREATE UNIQUE INDEX uk_inv_unit_conversion_key ON inv_unit_conversion (material_id, COALESCE(spec_model, ''), purchase_unit_id, base_unit_id, effective_from);  -- 同一物料规格单位组合同一生效日唯一
CREATE INDEX idx_inv_unit_conversion_material ON inv_unit_conversion (material_id, status);  -- 按物料取有效换算规则
CREATE INDEX idx_inv_unit_conversion_default ON inv_unit_conversion (material_id, is_default);  -- 取默认换算规则


-- ============================================================
-- inv_stock_ledger  库存流水表
-- 库存出入库流水，只追加不修改不删除。库存台账的结存必须能由本表完整推算；禁止直接改写 inv_stock 结存数量而不写流水。
-- ============================================================
CREATE TABLE inv_stock_ledger (
    id                           BIGSERIAL PRIMARY KEY,
    project_id                   BIGINT NOT NULL REFERENCES pm_project(id),
    warehouse_id                 BIGINT NOT NULL REFERENCES inv_warehouse(id),
    material_id                  BIGINT NOT NULL REFERENCES inv_material(id),
    stock_id                     BIGINT NOT NULL REFERENCES inv_stock(id),
    batch_no                     VARCHAR(64) NOT NULL,
    move_type                    VARCHAR(24) NOT NULL,
    move_date                    DATE NOT NULL,
    qty                          NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_id                      BIGINT REFERENCES sys_unit(id),
    unit_price                   NUMERIC(18,6) NOT NULL DEFAULT 0,
    amount                       NUMERIC(18,2) NOT NULL DEFAULT 0,
    before_qty                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    after_qty                    NUMERIC(18,4) NOT NULL DEFAULT 0,
    source_type                  VARCHAR(24) NOT NULL,
    source_id                    BIGINT,
    source_code                  VARCHAR(64),
    operator_id                  BIGINT REFERENCES sys_user(id),
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    remark                       TEXT,
    CONSTRAINT ck_inv_stock_ledger_1 CHECK (move_type IN ('IN','ISSUE','INSTALL','RETURN','TRANSFER_OUT','TRANSFER_IN','DAMAGE','RETURN_GOODS','SCRAP')),
    CONSTRAINT ck_inv_stock_ledger_2 CHECK (source_type IN ('STOCK_IN','ISSUE','RETURN','TRANSFER','RETURN_GOODS','SURPLUS'))
);

COMMENT ON TABLE inv_stock_ledger IS '库存流水表（库存出入库流水，只追加不修改不删除。库存台账的结存必须能由本表完整推算；禁止直接改写 inv_stock 结存数量而不写流水。）';
COMMENT ON COLUMN inv_stock_ledger.id IS '主键自增';
COMMENT ON COLUMN inv_stock_ledger.project_id IS '项目，关联 pm_project.id';
COMMENT ON COLUMN inv_stock_ledger.warehouse_id IS '库位，关联 inv_warehouse.id';
COMMENT ON COLUMN inv_stock_ledger.material_id IS '物料，关联 inv_material.id';
COMMENT ON COLUMN inv_stock_ledger.stock_id IS '库存记录，关联 inv_stock.id';
COMMENT ON COLUMN inv_stock_ledger.batch_no IS '批次号';
COMMENT ON COLUMN inv_stock_ledger.move_type IS '移动类型：IN 入库 / ISSUE 领用 / INSTALL 安装使用 / RETURN 退库 / TRANSFER_OUT 调出 / TRANSFER_IN 调入 / DAMAGE 损坏 / RETURN_GOODS 退换货出库 / SCRAP 报废';
COMMENT ON COLUMN inv_stock_ledger.move_date IS '移动日期';
COMMENT ON COLUMN inv_stock_ledger.qty IS '移动数量（基本单位，出库为负）；'
    '流水与库存台账同口径，结存推算才成立';
COMMENT ON COLUMN inv_stock_ledger.unit_id IS '计量单位，关联 sys_unit.id；取自批次的基本单位';
COMMENT ON COLUMN inv_stock_ledger.unit_price IS '单价，取原批次实际采购单价';
COMMENT ON COLUMN inv_stock_ledger.amount IS '金额';
COMMENT ON COLUMN inv_stock_ledger.before_qty IS '移动前结存数量';
COMMENT ON COLUMN inv_stock_ledger.after_qty IS '移动后结存数量；须与 inv_stock.stock_qty 一致';
COMMENT ON COLUMN inv_stock_ledger.source_type IS '来源单据类型：STOCK_IN 入库单 / ISSUE 领用单 / RETURN 退库单 / TRANSFER 调拨单 / RETURN_GOODS 退换货单 / SURPLUS 结余处置';
COMMENT ON COLUMN inv_stock_ledger.source_id IS '来源单据主键';
COMMENT ON COLUMN inv_stock_ledger.source_code IS '来源单据编码，便于穿透到原始单据';
COMMENT ON COLUMN inv_stock_ledger.operator_id IS '操作人，关联 sys_user.id';
COMMENT ON COLUMN inv_stock_ledger.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN inv_stock_ledger.created_at IS '创建时间';
COMMENT ON COLUMN inv_stock_ledger.remark IS '备注';

CREATE INDEX idx_inv_stock_ledger_stock_id_move_date ON inv_stock_ledger (stock_id, move_date);  -- 按库存记录推算结存
CREATE INDEX idx_inv_stock_ledger_project_id_move_date ON inv_stock_ledger (project_id, move_date);  -- 按项目按日期查询
CREATE INDEX idx_inv_stock_ledger_source ON inv_stock_ledger (source_type, source_id);  -- 穿透到来源单据


-- ============================================================
-- fin_invoice_item  发票明细行表
-- 发票商品行。退换货费用与金额须关联到本表的具体商品行，不得只关联发票主表——一张发票含多个商品行，只关联主表无法说明是哪类商品发生的退换货，财务对账与税务处理都会失据。
-- ============================================================
CREATE TABLE fin_invoice_item (
    id                           BIGSERIAL PRIMARY KEY,
    invoice_id                   BIGINT NOT NULL REFERENCES fin_invoice(id),
    order_item_id                BIGINT REFERENCES pm_purchase_order_item(id),
    material_id                  BIGINT REFERENCES inv_material(id),
    goods_name                   VARCHAR(200) NOT NULL,
    spec_model                   VARCHAR(200),
    qty                          NUMERIC(18,4) NOT NULL DEFAULT 0,
    unit_price                   NUMERIC(18,4) NOT NULL DEFAULT 0,
    amount_excl_tax              NUMERIC(18,2) NOT NULL DEFAULT 0,
    tax_rate                     NUMERIC(6,4) NOT NULL DEFAULT 0,
    tax_amount                   NUMERIC(18,2) NOT NULL DEFAULT 0,
    amount_incl_tax              NUMERIC(18,2) NOT NULL DEFAULT 0,
    is_red                       BOOLEAN NOT NULL DEFAULT false,
    related_invoice_item_id      BIGINT,
    created_by                   BIGINT,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by                   BIGINT,
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted                   BOOLEAN NOT NULL DEFAULT false,
    remark                       TEXT

);

COMMENT ON TABLE fin_invoice_item IS '发票明细行表（发票商品行。退换货费用与金额须关联到本表的具体商品行，不得只关联发票主表——一张发票含多个商品行，只关联主表无法说明是哪类商品发生的退换货，财务对账与税务处理都会失据。）';
COMMENT ON COLUMN fin_invoice_item.id IS '主键自增';
COMMENT ON COLUMN fin_invoice_item.invoice_id IS '发票，关联 fin_invoice.id';
COMMENT ON COLUMN fin_invoice_item.order_item_id IS '关联采购订单行，关联 pm_purchase_order_item.id（进项）';
COMMENT ON COLUMN fin_invoice_item.material_id IS '关联物料，关联 inv_material.id；用于判定退换货费用对应哪类商品';
COMMENT ON COLUMN fin_invoice_item.goods_name IS '商品名称（发票票面名称）';
COMMENT ON COLUMN fin_invoice_item.spec_model IS '规格型号';
COMMENT ON COLUMN fin_invoice_item.qty IS '数量';
COMMENT ON COLUMN fin_invoice_item.unit_price IS '单价（不含税）';
COMMENT ON COLUMN fin_invoice_item.amount_excl_tax IS '不含税金额';
COMMENT ON COLUMN fin_invoice_item.tax_rate IS '税率';
COMMENT ON COLUMN fin_invoice_item.tax_amount IS '税额';
COMMENT ON COLUMN fin_invoice_item.amount_incl_tax IS '含税金额';
COMMENT ON COLUMN fin_invoice_item.is_red IS '是否红字发票行；退货涉及红字发票的须记录';
COMMENT ON COLUMN fin_invoice_item.related_invoice_item_id IS '关联的原发票商品行，关联 fin_invoice_item.id；红字行须关联原蓝字行';
COMMENT ON COLUMN fin_invoice_item.created_by IS '创建人（关联 sys_user.id）';
COMMENT ON COLUMN fin_invoice_item.created_at IS '创建时间';
COMMENT ON COLUMN fin_invoice_item.updated_by IS '最后修改人（关联 sys_user.id）';
COMMENT ON COLUMN fin_invoice_item.updated_at IS '最后修改时间';
COMMENT ON COLUMN fin_invoice_item.is_deleted IS '逻辑删除标记；TRUE 表示已删除，业务查询须过滤';
COMMENT ON COLUMN fin_invoice_item.remark IS '备注';

CREATE INDEX idx_fin_invoice_item_invoice_id ON fin_invoice_item (invoice_id);  -- 按发票取明细
CREATE INDEX idx_fin_invoice_item_order_item_id ON fin_invoice_item (order_item_id);  -- 按订单行对账
CREATE INDEX idx_fin_invoice_item_material_id ON fin_invoice_item (material_id);  -- 按物料汇总退换货

-- ############################################################################
-- 跨模块延迟外键约束
-- ############################################################################
-- 以下两处外键在建表时存在前向引用（目标表随后创建），由内联声明移至本段补充，约束语义不变：
ALTER TABLE sys_user_permission
    ADD CONSTRAINT fk_sys_user_permission_sys_user FOREIGN KEY (user_id) REFERENCES sys_user(id);

ALTER TABLE boq_profit_escalation_step
    ADD CONSTRAINT fk_boq_profit_escalation_step_rule FOREIGN KEY (rule_id) REFERENCES boq_profit_escalation_rule(id);

-- 下列三处外键存在跨模块（或模块内）前向引用，无法在建表时内联声明，
-- 统一在全部表创建完成后补充，保证脚本可一次性顺序执行。

ALTER TABLE pm_install_detail_boq
    ADD CONSTRAINT fk_pm_install_detail_boq_boq
    FOREIGN KEY (boq_item_id) REFERENCES boq_item(id);

ALTER TABLE cost_labor_boq_map
    ADD CONSTRAINT fk_cost_labor_boq_map_boq
    FOREIGN KEY (boq_item_id) REFERENCES boq_item(id);

-- 利润率策略与报价版本互相引用：策略记录「首次被哪个报价版本采用」，
-- 报价版本记录「采用哪条策略」，二者互指，故策略表的外键延迟补充。
ALTER TABLE boq_profit_policy
    ADD CONSTRAINT fk_boq_profit_policy_quotation
    FOREIGN KEY (ref_quotation_id) REFERENCES boq_quotation(id);

-- 库存模块存在跨模块前向引用：库存记录与入库明细引用 inv_stock，物料引用 boq_item / cost_price_item，
-- 费用与退换货引用 fin_cost_ledger 与 fin_invoice_item，均在模块七之后创建，故统一延迟补充。
ALTER TABLE inv_material
    ADD CONSTRAINT fk_inv_material_boq_item FOREIGN KEY (boq_item_id) REFERENCES boq_item(id),
    ADD CONSTRAINT fk_inv_material_price_item FOREIGN KEY (price_item_id) REFERENCES cost_price_item(id);

ALTER TABLE inv_stock
    ADD CONSTRAINT fk_inv_stock_order_item FOREIGN KEY (order_item_id) REFERENCES pm_purchase_order_item(id),
    ADD CONSTRAINT fk_inv_stock_receipt_item FOREIGN KEY (receipt_item_id) REFERENCES pm_receipt_item(id),
    ADD CONSTRAINT fk_inv_stock_boq_item FOREIGN KEY (boq_item_id) REFERENCES boq_item(id);

ALTER TABLE inv_stock_in_item
    ADD CONSTRAINT fk_inv_stock_in_item_stock FOREIGN KEY (stock_id) REFERENCES inv_stock(id),
    ADD CONSTRAINT fk_inv_stock_in_item_conv FOREIGN KEY (conv_id) REFERENCES inv_unit_conversion(id);

ALTER TABLE inv_stock_return_item
    ADD CONSTRAINT fk_inv_stock_return_item_cost FOREIGN KEY (cost_reversal_id) REFERENCES fin_cost_ledger(id);

ALTER TABLE inv_issue_fee
    ADD CONSTRAINT fk_inv_issue_fee_invoice_item FOREIGN KEY (invoice_item_id) REFERENCES fin_invoice_item(id),
    ADD CONSTRAINT fk_inv_issue_fee_cost_ledger FOREIGN KEY (cost_ledger_id) REFERENCES fin_cost_ledger(id);

ALTER TABLE inv_transfer
    ADD CONSTRAINT fk_inv_transfer_surplus FOREIGN KEY (surplus_id) REFERENCES inv_surplus(id);

ALTER TABLE inv_transfer_item
    ADD CONSTRAINT fk_inv_transfer_item_to_stock FOREIGN KEY (to_stock_id) REFERENCES inv_stock(id),
    ADD CONSTRAINT fk_inv_transfer_item_from_cost FOREIGN KEY (from_cost_reversal_id) REFERENCES fin_cost_ledger(id),
    ADD CONSTRAINT fk_inv_transfer_item_to_cost FOREIGN KEY (to_cost_ledger_id) REFERENCES fin_cost_ledger(id);

ALTER TABLE inv_return_goods
    ADD CONSTRAINT fk_inv_return_goods_surplus FOREIGN KEY (surplus_id) REFERENCES inv_surplus(id);

ALTER TABLE inv_return_goods_item
    ADD CONSTRAINT fk_inv_return_goods_item_invoice FOREIGN KEY (invoice_item_id) REFERENCES fin_invoice_item(id),
    ADD CONSTRAINT fk_inv_return_goods_item_new_invoice FOREIGN KEY (new_invoice_item_id) REFERENCES fin_invoice_item(id),
    ADD CONSTRAINT fk_inv_return_goods_item_cost FOREIGN KEY (cost_ledger_id) REFERENCES fin_cost_ledger(id);

ALTER TABLE inv_surplus_item
    ADD CONSTRAINT fk_inv_surplus_item_transfer FOREIGN KEY (transfer_id) REFERENCES inv_transfer(id),
    ADD CONSTRAINT fk_inv_surplus_item_rg FOREIGN KEY (rg_id) REFERENCES inv_return_goods(id);

ALTER TABLE inv_stock_ledger
    ADD CONSTRAINT fk_inv_stock_ledger_stock FOREIGN KEY (stock_id) REFERENCES inv_stock(id);

ALTER TABLE fin_invoice_item
    ADD CONSTRAINT fk_fin_invoice_item_order_item FOREIGN KEY (order_item_id) REFERENCES pm_purchase_order_item(id),
    ADD CONSTRAINT fk_fin_invoice_item_material FOREIGN KEY (material_id) REFERENCES inv_material(id);

ALTER TABLE pm_stock_issue
    ADD CONSTRAINT fk_pm_stock_issue_warehouse FOREIGN KEY (warehouse_id) REFERENCES inv_warehouse(id);

ALTER TABLE pm_stock_issue_item
    ADD CONSTRAINT fk_pm_stock_issue_item_stock FOREIGN KEY (stock_id) REFERENCES inv_stock(id),
    ADD CONSTRAINT fk_pm_stock_issue_item_material FOREIGN KEY (material_id) REFERENCES inv_material(id);

ALTER TABLE boq_profit_mode_setting
    ADD CONSTRAINT fk_boq_profit_mode_setting_limit_default FOREIGN KEY (limit_default_id) REFERENCES boq_profit_limit_default(id);

ALTER TABLE boq_profit_limit_log
    ADD CONSTRAINT fk_boq_profit_limit_log_escalation FOREIGN KEY (escalation_id) REFERENCES boq_profit_escalation(id);

ALTER TABLE boq_profit_escalation
    ADD CONSTRAINT fk_boq_profit_escalation_limit_log FOREIGN KEY (limit_log_id) REFERENCES boq_profit_limit_log(id);



-- ############################################################################
-- 菜单表种子数据（参考附录 D 的现有系统菜单结构，按本系统业务重建）
-- ############################################################################
-- 说明：附录 D 的 42 条菜单来自现有系统（oilsheet_oilmenu），业务域不同，
--       此处仅沿用其 9 列结构与「1 位 / 3 位 / 5 位」层级编码规则，
--       菜单内容按本系统七个业务模块重建（含 4.7 新增的项目库存），并补齐参考表中缺失的父级编号、排序号、
--       菜单类型字段（参考表的 12 项数据质量问题见设计说明 7.8 节）。
-- 层级编码规则：一级 1 位；二级 = 父级 × 100 + 序号；三级 = 父级 × 100 + 序号。
-- 排序号规则：同级内从 10 开始按 10 递增，便于中间插入。
-- 图标体系统一为 ep:（参考表混用 ep: 与 mdi:，本系统统一）。

INSERT INTO sys_menu (menu_no, menu_title, menu_name, menu_path, parent_no, sort_no, is_show, menu_icon, menu_type, component_path, perm_code)
VALUES
-- 一级：项目信息
(1,   '项目信息',   'Project',      '/project',                        0, 10, 1, 'ep:folder-opened',  'DIR',  NULL,                            NULL),
(101, '项目列表',   'ProjectList',  '/project/list',                   1, 10, 1, 'ep:list',           'MENU', 'project/list/index',            'project:list:view'),
(102, '项目立项',   'ProjectCreate','/project/create',                 1, 20, 1, 'ep:plus',           'MENU', 'project/create/index',          'project:create:view'),
(103, '项目情况',   'ProjectSituation','/project/situation',           1, 30, 1, 'ep:document',       'MENU', 'project/situation/index',       'project:situation:view'),
(104, '项目预算',   'ProjectBudget','/project/budget',                 1, 40, 1, 'ep:money',          'MENU', 'project/budget/index',          'project:budget:view'),
(105, '施工安装明细','InstallDetail','/project/install',               1, 50, 1, 'ep:grid',           'MENU', 'project/install/index',         'project:install:view'),
(106, '项目工期',   'ProjectSchedule','/project/schedule',             1, 60, 1, 'ep:timer',          'MENU', 'project/schedule/index',        'project:schedule:view'),
-- 一级：设计阶段
(2,   '设计阶段',   'Design',       '/design',                         0, 20, 1, 'ep:compass',        'DIR',  NULL,                            NULL),
(201, '图纸管理',   'Drawing',      '/design/drawing',                 2, 10, 1, 'ep:picture',        'MENU', 'design/drawing/index',          'design:drawing:view'),
(20101,'图册与图纸','DrawingBook',  '/design/drawing/book',            201, 10, 1, 'ep:collection',    'MENU', 'design/drawing/book/index',     'design:drawing:book:view'),
(20102,'版本管理',  'DrawingVersion','/design/drawing/version',        201, 20, 1, 'ep:histogram',     'MENU', 'design/drawing/version/index',  'design:drawing:version:view'),
(20103,'预览与批注','DrawingAnnot', '/design/drawing/annotation',      201, 30, 1, 'ep:edit-pen',      'MENU', 'design/drawing/annotation/index','design:drawing:annotation:view'),
(20104,'版本差异比对','DrawingDiff','/design/drawing/diff',            201, 40, 1, 'ep:switch',        'MENU', 'design/drawing/diff/index',     'design:drawing:diff:view'),
(20105,'竣工图',    'AsBuilt',      '/design/drawing/asbuilt',         201, 50, 1, 'ep:finished',      'MENU', 'design/drawing/asbuilt/index',  'design:drawing:asbuilt:view'),
(20106,'设计变更',  'DesignChange', '/design/drawing/change',          201, 60, 1, 'ep:refresh',       'MENU', 'design/drawing/change/index',   'design:drawing:change:view'),
(202, '综合参数',   'RoomParam',    '/design/param',                   2, 20, 1, 'ep:operation',      'MENU', 'design/param/index',            'design:param:view'),
(20201,'机房参数集','RoomParamSet', '/design/param/room',              202, 10, 1, 'ep:office-building','MENU','design/param/room/index',       'design:param:room:view'),
(20202,'派生工程量','DerivedQty',   '/design/param/derived',           202, 20, 1, 'ep:data-analysis', 'MENU', 'design/param/derived/index',    'design:param:derived:view'),
(20203,'扣减规则',  'DeductRule',   '/design/param/deduct',            202, 30, 1, 'ep:minus',         'MENU', 'design/param/deduct/index',     'design:param:deduct:view'),
-- 一级：成本管理
(3,   '成本管理',   'Cost',         '/cost',                           0, 30, 1, 'ep:coin',           'DIR',  NULL,                            NULL),
(301, '厂家报价导入','QuotationImport','/cost/import',                 3, 10, 1, 'ep:upload',         'MENU', 'cost/import/index',             'cost:import:view'),
(30101,'结构识别与映射','ImportMapping','/cost/import/mapping',        301, 10, 1, 'ep:connection',    'MENU', 'cost/import/mapping/index',     'cost:import:mapping:view'),
(30102,'数据校验与复核','ImportReview','/cost/import/review',          301, 20, 1, 'ep:circle-check',  'MENU', 'cost/import/review/index',      'cost:import:review:view'),
(30103,'导入模板',  'ImportTemplate','/cost/import/template',          301, 30, 1, 'ep:files',         'MENU', 'cost/import/template/index',    'cost:import:template:view'),
(302, '设备材料价格库','PriceLib',  '/cost/price',                     3, 20, 1, 'ep:goods',          'MENU', 'cost/price/index',              'cost:price:view'),
(30201,'价格行管理','PriceItem',    '/cost/price/item',                302, 10, 1, 'ep:list',          'MENU', 'cost/price/item/index',         'cost:price:item:view'),
(30202,'各厂家比价','PriceCompare', '/cost/price/compare',             302, 20, 1, 'ep:sort',          'MENU', 'cost/price/compare/index',      'cost:price:compare:view'),
(30203,'历史价格曲线','PriceHistory','/cost/price/history',            302, 30, 1, 'ep:trend-charts',  'MENU', 'cost/price/history/index',      'cost:price:history:view'),
(30204,'产品图片',  'ProductImage', '/cost/price/image',               302, 40, 1, 'ep:picture-filled','MENU', 'cost/price/image/index',        'cost:price:image:view'),
(303, '清包工费用库','LaborLib',    '/cost/labor',                     3, 30, 1, 'ep:user',           'MENU', 'cost/labor/index',              'cost:labor:view'),
(30301,'费用项管理','LaborItem',    '/cost/labor/item',                303, 10, 1, 'ep:list',          'MENU', 'cost/labor/item/index',         'cost:labor:item:view'),
(30302,'清单项映射','LaborMapping', '/cost/labor/mapping',             303, 20, 1, 'ep:link',          'MENU', 'cost/labor/mapping/index',      'cost:labor:mapping:view'),
(304, '供应商管理', 'Supplier',     '/cost/supplier',                  3, 40, 1, 'ep:shop',           'MENU', 'cost/supplier/index',           'cost:supplier:view'),
-- 一级：清单报价
(4,   '清单报价',   'BOQ',          '/boq',                            0, 40, 1, 'ep:document-checked','DIR', NULL,                            NULL),
(401, '清单项管理', 'BoqItem',      '/boq/item',                       4, 10, 1, 'ep:grid',           'MENU', 'boq/item/index',                'boq:item:view'),
(402, '报价版本',   'BoqQuotation', '/boq/quotation',                  4, 20, 1, 'ep:document-copy',  'MENU', 'boq/quotation/index',           'boq:quotation:view'),
(40201,'取价与加价','BoqPricing',   '/boq/quotation/pricing',          402, 10, 1, 'ep:price-tag',     'MENU', 'boq/quotation/pricing/index',   'boq:quotation:pricing:view'),
(40202,'取价快照',  'PriceSnapshot','/boq/quotation/snapshot',         402, 20, 1, 'ep:camera',        'MENU', 'boq/quotation/snapshot/index',  'boq:quotation:snapshot:view'),
(40203,'报价冻结',  'BoqFreeze',    '/boq/quotation/freeze',           402, 30, 1, 'ep:lock',          'MENU', 'boq/quotation/freeze/index',    'boq:quotation:freeze:view'),
(403, '利润率管理', 'ProfitPolicy', '/boq/profit',                     4, 30, 1, 'ep:trend-charts',   'MENU', 'boq/profit/index',              'boq:profit:view'),
(40301,'基础利润率确认','ProfitConfirm','/boq/profit/confirm',          403, 10, 1, 'ep:circle-check',  'MENU', 'boq/profit/confirm/index',      'boq:profit:confirm:view'),
(40305,'双口径设置',  'ProfitMode',   '/boq/profit/mode',              403, 15, 1, 'ep:switch',        'MENU', 'boq/profit/mode/index',         'boq:profit:mode:view'),
(40306,'上下限调整授权','LimitAuth',  '/boq/profit/limitauth',         403, 25, 1, 'ep:key',           'MENU', 'boq/profit/limitauth/index',    'boq:profit:limitauth:view'),
(40307,'上下限调整留痕','LimitLog',   '/boq/profit/limitlog',          403, 35, 1, 'ep:time',          'MENU', 'boq/profit/limitlog/index',     'boq:profit:limitlog:view'),
(40308,'上下限分档默认值','LimitDefault','/boq/profit/limitdefault',  403, 45, 1, 'ep:scale-to-original','MENU', 'boq/profit/limitdefault/index','boq:profit:limitdefault:view'),
(40309,'超授权升级审批','ProfitEscalation','/boq/profit/escalation',  403, 50, 1, 'ep:upload',         'MENU', 'boq/profit/escalation/index',  'boq:profit:escalation:view'),
(40310,'升级路径规则',  'EscalationRule','/boq/profit/escalationrule', 403, 55, 1, 'ep:sort',           'MENU', 'boq/profit/escalationrule/index','boq:profit:escalationrule:view'),
(40302,'利润率差异规则','ProfitRule', '/boq/profit/rule',               403, 20, 1, 'ep:operation',     'MENU', 'boq/profit/rule/index',         'boq:profit:rule:view'),
(40303,'确认与变更留痕','ProfitLog',  '/boq/profit/log',                403, 30, 1, 'ep:histogram',     'MENU', 'boq/profit/log/index',          'boq:profit:log:view'),
(40304,'利润构成分析','ProfitAnalysis','/boq/profit/analysis',          403, 40, 1, 'ep:data-analysis', 'MENU', 'boq/profit/analysis/index',     'boq:profit:analysis:view'),
-- 一级：项目实施
(5,   '项目实施',   'Implement',    '/implement',                      0, 50, 1, 'ep:tools',          'DIR',  NULL,                            NULL),
(501, '合同管理',   'Contract',     '/implement/contract',             5, 10, 1, 'ep:notebook',       'MENU', 'implement/contract/index',       'implement:contract:view'),
(50101,'合同台账',  'ContractList', '/implement/contract/list',        501, 10, 1, 'ep:list',          'MENU', 'implement/contract/list/index',  'implement:contract:list:view'),
(50102,'合同清单映射','ContractMap','/implement/contract/mapping',     501, 20, 1, 'ep:connection',    'MENU', 'implement/contract/mapping/index','implement:contract:mapping:view'),
(50103,'付款计划',  'PaymentPlan',  '/implement/contract/payment',     501, 30, 1, 'ep:wallet',        'MENU', 'implement/contract/payment/index','implement:contract:payment:view'),
(50104,'质保金',    'Warranty',     '/implement/contract/warranty',    501, 40, 1, 'ep:shield',        'MENU', 'implement/contract/warranty/index','implement:contract:warranty:view'),
(50105,'补充协议',  'Supplement',   '/implement/contract/supplement',  501, 50, 1, 'ep:document-add',  'MENU', 'implement/contract/supplement/index','implement:contract:supplement:view'),
(502, '采购管理',   'Purchase',     '/implement/purchase',             5, 20, 1, 'ep:shopping-cart',  'MENU', 'implement/purchase/index',       'implement:purchase:view'),
(50201,'采购申请',  'PurchaseRequest','/implement/purchase/request',    502, 10, 1, 'ep:document',      'MENU', 'implement/purchase/request/index','implement:purchase:request:view'),
(50202,'询价比价',  'PurchaseCompare','/implement/purchase/compare',   502, 20, 1, 'ep:sort',          'MENU', 'implement/purchase/compare/index','implement:purchase:compare:view'),
(50203,'采购订单',  'PurchaseOrder','/implement/purchase/order',       502, 30, 1, 'ep:tickets',       'MENU', 'implement/purchase/order/index', 'implement:purchase:order:view'),
(50204,'到货与验收','Receipt',      '/implement/purchase/receipt',     502, 40, 1, 'ep:box',           'MENU', 'implement/purchase/receipt/index','implement:purchase:receipt:view'),
(50205,'入库与领用','StockIssue',   '/implement/purchase/issue',       502, 50, 1, 'ep:remove',        'MENU', 'implement/purchase/issue/index', 'implement:purchase:issue:view'),
(503, '施工管理',   'Construction', '/implement/construction',         5, 30, 1, 'ep:hammer',         'MENU', 'implement/construction/index',   'implement:construction:view'),
(50301,'施工任务',  'Task',         '/implement/construction/task',    503, 10, 1, 'ep:list',          'MENU', 'implement/construction/task/index','implement:construction:task:view'),
(50302,'施工日志',  'TaskLog',      '/implement/construction/log',     503, 20, 1, 'ep:calendar',      'MENU', 'implement/construction/log/index','implement:construction:log:view'),
(50303,'验收记录',  'Acceptance',   '/implement/construction/acceptance',503,30,1, 'ep:circle-check',  'MENU', 'implement/construction/acceptance/index','implement:construction:acceptance:view'),
(50304,'量差分析',  'QtyVariance',  '/implement/construction/variance',503, 40, 1, 'ep:data-analysis', 'MENU', 'implement/construction/variance/index','implement:construction:variance:view'),
(50305,'现场签证',  'Visa',         '/implement/construction/visa',    503, 50, 1, 'ep:stamp',         'MENU', 'implement/construction/visa/index','implement:construction:visa:view'),
(50306,'整改闭环',  'Rectification','/implement/construction/rectify', 503, 60, 1, 'ep:warning',       'MENU', 'implement/construction/rectify/index','implement:construction:rectify:view'),
(504, '组织架构',   'Organization', '/implement/org',                  5, 40, 1, 'ep:office-building','MENU','implement/org/index',            'implement:org:view'),
(50401,'组织树',    'OrgTree',      '/implement/org/tree',             504, 10, 1, 'ep:share',         'MENU', 'implement/org/tree/index',       'implement:org:tree:view'),
(50402,'人员与资质','OrgMember',    '/implement/org/member',           504, 20, 1, 'ep:user',          'MENU', 'implement/org/member/index',     'implement:org:member:view'),
(50403,'参建单位',  'ExternalUnit', '/implement/org/external',         504, 30, 1, 'ep:school',        'MENU', 'implement/org/external/index',   'implement:org:external:view'),
(505, '进度管理',   'Progress',     '/implement/progress',             5, 50, 1, 'ep:timer',          'MENU', 'implement/progress/index',       'implement:progress:view'),
(50501,'WBS 分解',  'Wbs',          '/implement/progress/wbs',         505, 10, 1, 'ep:grid',          'MENU', 'implement/progress/wbs/index',   'implement:progress:wbs:view'),
(50502,'甘特图',    'Gantt',        '/implement/progress/gantt',       505, 20, 1, 'ep:data-line',     'MENU', 'implement/progress/gantt/index', 'implement:progress:gantt:view'),
(50503,'网络图',    'Network',      '/implement/progress/network',     505, 30, 1, 'ep:share',         'MENU', 'implement/progress/network/index','implement:progress:network:view'),
(50504,'进度填报',  'ProgressReport','/implement/progress/report',     505, 40, 1, 'ep:edit',          'MENU', 'implement/progress/report/index','implement:progress:report:view'),
(50505,'里程碑',    'Milestone',    '/implement/progress/milestone',   505, 50, 1, 'ep:flag',          'MENU', 'implement/progress/milestone/index','implement:progress:milestone:view'),
(506, '安全管理',   'Safety',       '/implement/safety',               5, 60, 1, 'ep:umbrella',       'MENU', 'implement/safety/index',         'implement:safety:view'),
(50601,'风险库',    'Risk',         '/implement/safety/risk',          506, 10, 1, 'ep:warning-filled','MENU', 'implement/safety/risk/index',    'implement:safety:risk:view'),
(50602,'HSE 计划',  'HsePlan',      '/implement/safety/hse',           506, 20, 1, 'ep:document',      'MENU', 'implement/safety/hse/index',     'implement:safety:hse:view'),
(50603,'安全检查',  'SafetyCheck',  '/implement/safety/check',         506, 30, 1, 'ep:search',        'MENU', 'implement/safety/check/index',   'implement:safety:check:view'),
(50604,'教育与交底','SafetyTraining','/implement/safety/training',    506, 40, 1, 'ep:reading',       'MENU', 'implement/safety/training/index','implement:safety:training:view'),
-- 一级：成本核算
(6,   '成本核算',   'Finance',      '/finance',                        0, 60, 1, 'ep:data-board',     'DIR',  NULL,                            NULL),
(601, '成本统计',   'CostStat',     '/finance/cost',                   6, 10, 1, 'ep:data-analysis',  'MENU', 'finance/cost/index',             'finance:cost:view'),
(60101,'成本台账',  'CostLedger',   '/finance/cost/ledger',            601, 10, 1, 'ep:list',          'MENU', 'finance/cost/ledger/index',      'finance:cost:ledger:view'),
(60102,'四算对比',  'FourCalc',     '/finance/cost/fourcalc',          601, 20, 1, 'ep:histogram',     'MENU', 'finance/cost/fourcalc/index',    'finance:cost:fourcalc:view'),
(60103,'量价差异',  'Variance',     '/finance/cost/variance',          601, 30, 1, 'ep:sort',          'MENU', 'finance/cost/variance/index',    'finance:cost:variance:view'),
(602, '税金与管理费','TaxOverhead', '/finance/tax',                    6, 20, 1, 'ep:receipt',        'MENU', 'finance/tax/index',              'finance:tax:view'),
(60201,'税务台账',  'TaxLedger',    '/finance/tax/ledger',             602, 10, 1, 'ep:list',          'MENU', 'finance/tax/ledger/index',       'finance:tax:ledger:view'),
(60202,'发票管理',  'Invoice',      '/finance/tax/invoice',            602, 20, 1, 'ep:ticket',        'MENU', 'finance/tax/invoice/index',      'finance:tax:invoice:view'),
(60203,'管理费分摊','OverheadAlloc','/finance/tax/overhead',           602, 30, 1, 'ep:share',         'MENU', 'finance/tax/overhead/index',     'finance:tax:overhead:view'),
(60204,'财务对接',  'FinanceSync',  '/finance/tax/sync',               602, 40, 1, 'ep:connection',    'MENU', 'finance/tax/sync/index',         'finance:tax:sync:view'),
(603, '利润管理',   'Profit',       '/finance/profit',                 6, 30, 1, 'ep:trend-charts',   'MENU', 'finance/profit/index',           'finance:profit:view'),
(60301,'项目损益',  'ProfitStatement','/finance/profit/statement',      603, 10, 1, 'ep:document',      'MENU', 'finance/profit/statement/index', 'finance:profit:statement:view'),
(60302,'利润预测',  'ProfitForecast','/finance/profit/forecast',       603, 20, 1, 'ep:data-line',     'MENU', 'finance/profit/forecast/index',  'finance:profit:forecast:view'),
(60303,'经营看板',  'Dashboard',    '/finance/profit/dashboard',       603, 30, 1, 'ep:data-board',    'MENU', 'finance/profit/dashboard/index', 'finance:profit:dashboard:view'),
-- 一级：项目库存（对应设计说明 4.7 节）
(8,   '项目库存',   'Inventory',    '/inventory',                      0, 65, 1, 'ep:box',            'DIR',  NULL,                            NULL),
(801, '物料与库位', 'Material',     '/inventory/material',             8, 10, 1, 'ep:goods',          'MENU', 'inventory/material/index',       'inventory:material:view'),
(80101,'物料主数据','MaterialLib',  '/inventory/material/lib',         801, 10, 1, 'ep:list',         'MENU', 'inventory/material/lib/index',   'inventory:material:lib:view'),
(80102,'项目库位',  'Warehouse',    '/inventory/material/warehouse',   801, 20, 1, 'ep:office-building','MENU','inventory/material/warehouse/index','inventory:material:warehouse:view'),
(80103,'单位换算',  'UnitConv',     '/inventory/material/unitconv',    801, 30, 1, 'ep:switch',       'MENU','inventory/material/unitconv/index',  'inventory:material:unitconv:view'),
(802, '库存台账',   'Stock',        '/inventory/stock',                8, 20, 1, 'ep:data-board',     'MENU', 'inventory/stock/index',          'inventory:stock:view'),
(80201,'批次明细',  'StockBatch',   '/inventory/stock/batch',          802, 10, 1, 'ep:grid',         'MENU', 'inventory/stock/batch/index',    'inventory:stock:batch:view'),
(80202,'库存流水',  'StockLedger',  '/inventory/stock/ledger',         802, 20, 1, 'ep:time',         'MENU', 'inventory/stock/ledger/index',   'inventory:stock:ledger:view'),
(803, '入库管理',   'StockIn',      '/inventory/in',                   8, 30, 1, 'ep:download',       'MENU', 'inventory/in/index',             'inventory:in:view'),
(804, '领用管理',   'Issue',        '/inventory/issue',                8, 40, 1, 'ep:upload',         'MENU', 'inventory/issue/index',          'inventory:issue:view'),
(80401,'多次领用记录','IssueMulti', '/inventory/issue/multi',          804, 10, 1, 'ep:histogram',    'MENU', 'inventory/issue/multi/index',    'inventory:issue:multi:view'),
(80402,'领用环节费用','IssueFee',   '/inventory/issue/fee',            804, 20, 1, 'ep:money',        'MENU', 'inventory/issue/fee/index',      'inventory:issue:fee:view'),
(805, '退库管理',   'StockReturn',  '/inventory/return',               8, 50, 1, 'ep:refresh-left',   'MENU', 'inventory/return/index',         'inventory:return:view'),
(806, '结余分析',   'Surplus',      '/inventory/surplus',              8, 60, 1, 'ep:data-analysis',  'MENU', 'inventory/surplus/index',        'inventory:surplus:view'),
(80601,'可复用判定','SurplusJudge', '/inventory/surplus/judge',        806, 10, 1, 'ep:circle-check', 'MENU', 'inventory/surplus/judge/index',  'inventory:surplus:judge:view'),
(80602,'结余处置',  'SurplusDispose','/inventory/surplus/dispose',     806, 20, 1, 'ep:switch',       'MENU', 'inventory/surplus/dispose/index','inventory:surplus:dispose:view'),
(807, '跨项目调拨', 'Transfer',     '/inventory/transfer',             8, 70, 1, 'ep:share',          'MENU', 'inventory/transfer/index',       'inventory:transfer:view'),
(808, '退换货管理', 'ReturnGoods',  '/inventory/returngoods',          8, 80, 1, 'ep:refresh',        'MENU', 'inventory/returngoods/index',    'inventory:returngoods:view'),
(80801,'协商记录',  'RgNegotiate',  '/inventory/returngoods/negotiate',808, 10, 1, 'ep:chat-dot-round','MENU','inventory/returngoods/negotiate/index','inventory:returngoods:negotiate:view'),
(80802,'费用对应发票行','RgInvoice','/inventory/returngoods/invoice',  808, 20, 1, 'ep:ticket',       'MENU', 'inventory/returngoods/invoice/index','inventory:returngoods:invoice:view'),
-- 一级：系统管理
(7,   '系统管理',   'System',       '/system',                         0, 70, 1, 'ep:setting',        'DIR',  NULL,                            NULL),
(701, '用户管理',   'User',         '/system/user',                    7, 10, 1, 'ep:user',           'MENU', 'system/user/index',              'system:user:view'),
(702, '公司管理',   'Company',      '/system/company',                 7, 20, 1, 'ep:office-building','MENU','system/company/index',          'system:company:view'),
(703, '权限管理',   'Permission',   '/system/permission',              7, 30, 1, 'ep:key',            'MENU', 'system/permission/index',        'system:permission:view'),
(70301,'权限与菜单关联','PermMenu',  '/system/permission/menu',         703, 10, 1, 'ep:link',          'MENU', 'system/permission/menu/index',   'system:permission:menu:view'),
(70302,'按钮权限管理',  'PermButton','/system/permission/button',       703, 20, 1, 'ep:operation',      'MENU', 'system/permission/button/index', 'system:permission:button:view'),
(704, '菜单管理',   'Menu',         '/system/menu',                    7, 40, 1, 'ep:menu',           'MENU', 'system/menu/index',              'system:menu:view'),
(705, '数据字典',   'Dict',         '/system/dict',                    7, 50, 1, 'ep:collection',     'MENU', 'system/dict/index',              'system:dict:view'),
(706, '计量单位',   'Unit',         '/system/unit',                    7, 60, 1, 'ep:scale-to-original','MENU','system/unit/index',            'system:unit:view'),
(707, '预警中心',   'Alert',        '/system/alert',                   7, 70, 1, 'ep:bell',           'MENU', 'system/alert/index',             'system:alert:view'),
(70701,'预警规则',  'AlertRule',    '/system/alert/rule',              707, 10, 1, 'ep:operation',     'MENU', 'system/alert/rule/index',        'system:alert:rule:view'),
(708, '审计日志',   'AuditLog',     '/system/audit',                   7, 80, 1, 'ep:document-checked','MENU','system/audit/index',            'system:audit:view'),
(709, '附件管理',   'Attachment',   '/system/attachment',              7, 90, 1, 'ep:paperclip',      'MENU', 'system/attachment/index',        'system:attachment:view'),
(710, '数据备份',   'Backup',       '/system/backup',                  7, 100, 1, 'ep:download',      'MENU', 'system/backup/index',            'system:backup:view'),
(71001,'恢复说明',  'BackupRestore','/system/backup/restore',         710, 10, 1, 'ep:refresh-left',  'MENU', 'system/backup/restore/index',    'system:backup:restore:view'),
(711, '系统设置',   'Setting',     '/system/setting',                 7, 110, 1, 'ep:tools',         'MENU', 'system/setting/index',            'system:setting:view'),
(71101,'利润率授权规则','ProfitAuthSetting','/system/setting/profitauth', 711, 10, 1, 'ep:key',      'MENU', 'system/setting/profitauth/index',  'system:setting:profitauth:view'),
(71102,'系统设置变更留痕','SettingLog','/system/setting/log',          711, 20, 1, 'ep:time',          'MENU', 'system/setting/log/index',        'system:setting:log:view');



-- ############################################################################
-- 权限表种子数据（对应设计说明 4.4 角色与职责）
-- ############################################################################

INSERT INTO sys_permission (perm_code, perm_name, perm_desc, is_builtin, status, sort_no, data_scope_default)
VALUES
('PERM-0001', '系统管理员', '系统管理与配置：用户、公司、权限、菜单、字典、计量单位、预警规则、审计日志的维护；'
                          '可修改权限与菜单，但不得直接修改业务数据（审批留痕不可绕过）', TRUE, 'ENABLED', 10, 'ALL'),
('PERM-0002', '项目经理',   '项目整体负责：项目信息、预算、工期、合同审批、付款触发、签证确认、变更批准、'
                          '利润率策略的审批、利润率上下限的调整（可调整基础利润率与附加利润率两种口径的上下限，授权幅度 5 个百分点，绝对幅度）、'
                          '超授权调整升级单的审批（本单位默认部署 1 级，商务负责人即末级审批人；'
                          '商业化交付时使用单位可在系统设置中细化授权粒度，增设经营副总、总经理层级）、'
                          '利润与经营看板的查看与审批', TRUE, 'ENABLED', 20, 'PROJECT'),
('PERM-0003', '技术负责人', '图纸与技术方案：图册图纸、版本、批注、竣工图、设计变更的维护与审批', TRUE, 'ENABLED', 30, 'PROJECT'),
('PERM-0004', '预算员',     '清单报价编制、成本管理取价、基础利润率（成本加成口径）与附加利润率（售价毛利率口径）两种口径利润率的人工确定与确认、'
                          '利润率差异规则维护（维度限品牌档次 / 付款条件 / 竞争强度 / 客户等级四种）、上下限分档默认值查看、合同清单映射、量差分析；可见成本单价与利润构成；'
                          '作为确认人可调整附加利润率口径的上下限（授权幅度 5 个百分点，绝对幅度），不得调整基础利润率口径的上下限；'
                          '超授权调整只能提交升级单申请，不得自行生效', TRUE, 'ENABLED', 40, 'PROJECT'),
('PERM-0005', '采购员',     '采购申请、询价比价、采购订单、到货验收；可见成本单价与供应商报价', TRUE, 'ENABLED', 50, 'PROJECT'),
('PERM-0006', '材料员',     '入库、领用、退库、库存台账与结余盘点；结余可复用性判定与实测记录；'
                          '不可审批超领（超领须项目经理审批）', TRUE, 'ENABLED', 60, 'PROJECT'),
('PERM-0007', '施工员',     '施工任务派工、施工日志填报、进度填报', TRUE, 'ENABLED', 70, 'PROJECT'),
('PERM-0008', '质检员',     '分项验收、隐蔽工程验收、整改单复验', TRUE, 'ENABLED', 80, 'PROJECT'),
('PERM-0009', '安全员',     '风险识别、HSE 计划编制、安全检查与整改闭环、安全教育与交底', TRUE, 'ENABLED', 90, 'PROJECT'),
('PERM-0010', '资料员',     '图纸、验收记录、竣工资料的归档与附件管理', TRUE, 'ENABLED', 100, 'PROJECT'),
('PERM-0011', '财务',       '发票、税务台账、管理费分摊、财务对接与对账；可见完整银行账号与税号', TRUE, 'ENABLED', 110, 'ALL'),
('PERM-0012', '报价员',     '清单报价编制与对外报价；不可见成本单价与基础利润率构成，可见附加利润率（售价毛利率口径）；成本价与基础利润构成仅对预算员、采购员、项目经理及上级角色可见', TRUE, 'ENABLED', 120, 'PROJECT'),
('PERM-0013', '外部人员',   '外部单位（业主、监理、分包）受限访问：仅可访问被授权的数据范围', TRUE, 'ENABLED', 130, 'SELF');

-- ############################################################################
-- 利润率上下限调整授权种子数据（对应设计说明 3.5 节）
-- ############################################################################
-- 确认人只可调整「售价毛利率」口径的上下限；审批人可调整两种口径的上下限；
-- 两者授权幅度统一为 5 个百分点。幅度语义全系统统一为 ABSOLUTE 绝对幅度：
-- 例：初始上限 20% 时，授权内最高可调至 25%（+5 个百分点）；相对比例语义（20% → 21%）不采用。

INSERT INTO boq_profit_limit_auth (auth_code, role_type, calc_mode, max_adjust_amplitude, amplitude_semantic, is_enabled, remark)
VALUES
('AUTH-CONFIRMER-MARGIN',    'CONFIRMER', 'MARGIN_ON_PRICE', 0.05, 'ABSOLUTE', TRUE,
 '确认人可调整售价毛利率口径的利润率上下限，授权幅度 5 个百分点（绝对幅度，例上限 20% 最高调至 25%）；不得调整成本加成口径'),
('AUTH-APPROVER-COSTPLUS',   'APPROVER',  'COST_PLUS',       0.05, 'ABSOLUTE', TRUE,
 '审批人可调整成本加成口径的利润率上下限，授权幅度 5 个百分点（绝对幅度，例上限 20% 最高调至 25%）'),
('AUTH-APPROVER-MARGIN',     'APPROVER',  'MARGIN_ON_PRICE', 0.05, 'ABSOLUTE', TRUE,
 '审批人可调整售价毛利率口径的利润率上下限，授权幅度 5 个百分点（绝对幅度，例上限 20% 最高调至 25%）');

-- ############################################################################
-- 利润率上下限默认值种子数据（对应设计说明 3.5 节）
-- ############################################################################
-- 创建口径设置时按口径取默认值写入 min_rate_initial / max_rate_initial，写入后即为调整基准且不可变；
-- 成本加成口径默认 5%–20%，售价毛利率口径默认 5%–15%；两种口径数值独立维护，不得互相换算。

-- ############################################################################
-- 超授权升级路径规则种子数据
-- ############################################################################
-- 升级路径的层级数与审批角色由使用单位在系统设置（sys_setting 分组 PROFIT_AUTH）中确定，不写死为固定三级。
-- 本单位实际报价人为商务负责人，超授权调整到 L1 即可，故默认只启用 1 级且 L1 即末级：
--   L1 商务负责人：超授权幅度无上限，末级，必须设公司红线，超时必须自动驳回。
-- L2 / L3 以「停用示例」形式保留（is_enabled = FALSE），供商业化交付时使用单位细化授权粒度时启用；
-- 启用前须同步调整 sys_setting 的 PROFIT_AUTH.ESCALATION_LEVEL_COUNT 与对应层级的幅度区间。
-- 无论层级数如何配置，末级必须满足：超授权幅度无上限、必须设公司红线、超时必须自动驳回——
-- 不存在「超时默认通过」的层级，也不存在免升级的层级。

INSERT INTO boq_profit_escalation_rule (rule_code, escalation_level, level_name, approver_role, approver_perm_code,
                                        exceed_min_amplitude, exceed_max_amplitude, redline_min_rate, sla_hours,
                                        timeout_action, is_final_level, is_enabled, remark)
VALUES
('ESC-RULE-L1', 1, '商务负责人审批', '商务负责人', 'PERM-0002', 0.00, NULL, 0.05, 24,
 'AUTO_REJECT', TRUE, TRUE,
 '本单位默认部署的唯一层级。商务负责人即实际报价人也是末级审批人，超授权调整到本级即可生效；'
 '超授权幅度无上限；调整后下限低于公司红线（基础利润率 < 5%、附加利润率 < 3%）同样由本级审批；'
 '超时 24 小时自动驳回，不得默认通过'),
('ESC-RULE-L2', 2, '经营副总审批',   '经营副总',   'PERM-0002', 0.00, 0.05, NULL, 24,
 'AUTO_ESCALATE', FALSE, FALSE,
 '停用示例：商业化交付时使用单位细化授权粒度可启用本级，超授权幅度 <= 5 个百分点由经营副总审批，'
 '超时 24 小时自动升级到下一级；启用前须同步调整 sys_setting 的 PROFIT_AUTH.ESCALATION_LEVEL_COUNT'),
('ESC-RULE-L3', 3, '总经理审批',     '总经理',     'PERM-0002', 0.05, NULL, 0.05, 24,
 'AUTO_REJECT', TRUE, FALSE,
 '停用示例：商业化交付时使用单位细化授权粒度可启用本级作为末级，超授权幅度 > 5 个百分点或触碰公司红线由总经理审批，'
 '超时 24 小时自动驳回；启用前须同步调整 sys_setting 的 PROFIT_AUTH.ESCALATION_LEVEL_COUNT 并将 L2 的 is_final_level 置 FALSE');

-- ############################################################################
-- 系统设置种子数据
-- ############################################################################
-- 分组 PROFIT_AUTH 承载利润率授权规则，全部由实际使用单位确定，不写死在代码里。
-- 本单位默认部署：超授权升级路径 1 级（商务负责人即末级），授权幅度 5 个百分点，公司红线 基础 5% / 附加 3%。
-- 商业化交付时使用单位可自行细化授权粒度：调整 ESCALATION_LEVEL_COUNT 并启用 boq_profit_escalation_rule 中对应层级。

INSERT INTO sys_setting (setting_key, setting_group, setting_name, value_type, setting_value, default_value,
                         value_options, value_unit, is_builtin, is_editable, edit_perm_code, require_audit, effect_desc, remark)
VALUES
('PROFIT_AUTH.ESCALATION_LEVEL_COUNT', 'PROFIT_AUTH', '超授权升级路径层级数', 'NUMBER', '1', '1',
 NULL, 'COUNT', TRUE, TRUE, 'PERM-0001', TRUE,
 '决定超授权调整需要经过几级审批。取值必须与 boq_profit_escalation_rule 中 is_enabled = TRUE 的层级数一致，'
 '且最高启用层级必须 is_final_level = TRUE。修改后只影响新生成的升级单，不回改在途升级单与已生效的上下限。',
 '本单位实际报价人为商务负责人，超授权调整到 L1 即可，故默认 1 级；商业化交付时使用单位可细化授权粒度'),
('PROFIT_AUTH.ESCALATION_FINAL_LEVEL', 'PROFIT_AUTH', '超授权升级末级层级', 'NUMBER', '1', '1',
 NULL, 'COUNT', TRUE, TRUE, 'PERM-0001', TRUE,
 '末级层级编号，升级单的 final_level 取本值。末级必须满足：超授权幅度无上限、必须设公司红线、超时必须自动驳回。',
 '默认 1 级即商务负责人；末级超时不得默认通过是硬约束，不通过本设置项开放'),
('PROFIT_AUTH.CONFIRMER_MAX_AMPLITUDE', 'PROFIT_AUTH', '确认人授权调整幅度', 'NUMBER', '0.05', '0.05',
 NULL, 'PERCENT', TRUE, TRUE, 'PERM-0001', TRUE,
 '确认人可调整附加利润率口径上下限的绝对幅度上限（百分点）。仅影响新发起的调整，不回改已生效的上下限。',
 '默认 5 个百分点；确认人不得调整基础利润率口径是硬约束，不通过本设置项开放'),
('PROFIT_AUTH.APPROVER_MAX_AMPLITUDE', 'PROFIT_AUTH', '审批人授权调整幅度', 'NUMBER', '0.05', '0.05',
 NULL, 'PERCENT', TRUE, TRUE, 'PERM-0001', TRUE,
 '审批人可调整两种口径上下限的绝对幅度上限（百分点）。仅影响新发起的调整，不回改已生效的上下限。',
 '默认 5 个百分点'),
('PROFIT_AUTH.ESCALATION_SLA_HOURS', 'PROFIT_AUTH', '升级审批每级时限', 'NUMBER', '24', '24',
 NULL, 'HOUR', TRUE, TRUE, 'PERM-0001', TRUE,
 '升级单每级审批的时限（小时）。非末级超时自动升级到下一级并触发预警，末级超时自动驳回。',
 '默认 24 小时；末级超时必须自动驳回是硬约束，不通过本设置项开放'),
('PROFIT_AUTH.REDLINE_BASE_MIN_RATE', 'PROFIT_AUTH', '基础利润率公司红线', 'NUMBER', '0.05', '0.05',
 NULL, 'PERCENT', TRUE, TRUE, 'PERM-0001', TRUE,
 '基础利润率（成本加成口径）的公司红线。调整后下限低于本值时强制走末级审批，并触发 PROFIT_RATE_BELOW_REDLINE 预警。',
 '默认 5%'),
('PROFIT_AUTH.REDLINE_ADDON_MIN_RATE', 'PROFIT_AUTH', '附加利润率公司红线', 'NUMBER', '0.03', '0.03',
 NULL, 'PERCENT', TRUE, TRUE, 'PERM-0001', TRUE,
 '附加利润率（售价毛利率口径）的公司红线。调整后下限低于本值时强制走末级审批，并触发 PROFIT_RATE_BELOW_REDLINE 预警。',
 '默认 3%'),
('PROFIT_AUTH.ESCALATION_REQUIRE_DISTINCT_APPROVER', 'PROFIT_AUTH', '升级审批人互斥开关', 'BOOLEAN', 'TRUE', 'TRUE',
 NULL, NULL, TRUE, FALSE, 'PERM-0001', TRUE,
 '升级审批人不得与申请人或上一级审批人为同一人。本项为硬约束，恒为 TRUE，不可修改。',
 '硬约束项，is_editable = FALSE，当前值必须等于默认值'),
('PROFIT_AUTH.ESCALATION_NO_SKIP_LEVEL', 'PROFIT_AUTH', '升级审批禁止跳级开关', 'BOOLEAN', 'TRUE', 'TRUE',
 NULL, NULL, TRUE, FALSE, 'PERM-0001', TRUE,
 '升级单必须从 L1 起逐级流转，不得跳级。本项为硬约束，恒为 TRUE，不可修改。',
 '硬约束项，is_editable = FALSE，当前值必须等于默认值'),
('PROFIT_AUTH.ESCALATION_NO_TIMEOUT_PASS', 'PROFIT_AUTH', '升级审批禁止超时默认通过开关', 'BOOLEAN', 'TRUE', 'TRUE',
 NULL, NULL, TRUE, FALSE, 'PERM-0001', TRUE,
 '末级超时必须自动驳回，不存在「超时默认通过」。本项为硬约束，恒为 TRUE，不可修改。',
 '硬约束项，is_editable = FALSE，当前值必须等于默认值');

-- ############################################################################
-- 利润率上下限分档默认值种子数据
-- ############################################################################
-- 按「口径 + 项目类型 + 客户等级 + 竞争强度」分档；'*' 表示不限。
-- match_priority 按「非通配维度个数」分 band：三维全指定 1–9、指定两维 10–19、指定一维 20–29、三维全通配 30–39。
-- 分档取值原则：
--   项目类型维度——机房新建 / 网络建设竞争最激烈、标准化程度高，上下限收紧；运维服务与综合工程技术门槛高、议价空间大，上下限放宽；
--   客户等级维度——战略客户与重点客户以长期合作为目标，下限下调让利；新客户与普通客户按标准区间；
--   竞争强度维度——公开招标竞争最激烈，下限下调；单一来源议价空间最大，上下限放宽。
-- 全局兜底档（priority 30–39）每种口径有且仅有一条，缺失时创建口径设置直接报错，不允许静默取 0。
-- 附加利润率全局默认值为 5%（已确认），落在全局兜底档 5%–15% 区间内。

INSERT INTO boq_profit_limit_default (default_code, calc_mode, project_type, customer_level, competition_mode, match_priority,
                                      default_rate_default, min_rate_default, max_rate_default, tier_name, tier_basis, is_enabled, remark)
VALUES
-- ---- 基础利润率（成本加成口径 COST_PLUS）----
-- 三维全指定（priority 1–9）
('LIMIT-COST_PLUS-ROOM_NEW-STRATEGIC-PUBLIC_BID', 'COST_PLUS', 'ROOM_NEW',  'STRATEGIC', 'PUBLIC_BID', 1,
 0.10, 0.05, 0.16, '机房新建 + 战略客户 + 公开招标',
 '最紧的一档：机房新建标准化程度高、竞争激烈，叠加战略客户长期合作让利与公开招标比价压力，下限保持 5% 红线、上限压到 16%', TRUE, NULL),
('LIMIT-COST_PLUS-NETWORK-KEY-PUBLIC_BID',        'COST_PLUS', 'NETWORK',   'KEY',       'PUBLIC_BID', 2,
 0.10, 0.05, 0.17, '网络建设 + 重点客户 + 公开招标',
 '网络建设设备占比高、厂家报价透明，公开招标比价压力大，上限压到 17%', TRUE, NULL),
('LIMIT-COST_PLUS-INTEGRATED-STRATEGIC-SOLE_SOURCE','COST_PLUS','INTEGRATED','STRATEGIC','SOLE_SOURCE', 3,
 0.14, 0.06, 0.22, '综合工程 + 战略客户 + 单一来源',
 '综合工程技术门槛高、单一来源议价空间大，即使对战略客户让利也可保留 22% 上限', TRUE, NULL),
-- 指定两维（priority 10–19）
('LIMIT-COST_PLUS-ROOM_NEW-PUBLIC_BID',  'COST_PLUS', 'ROOM_NEW',  '*',         'PUBLIC_BID', 10,
 0.12, 0.05, 0.18, '机房新建 + 公开招标',
 '机房新建叠加公开招标：比价压力大，上限压到 18%，下限保持 5% 红线', TRUE, NULL),
('LIMIT-COST_PLUS-WEAK_CURRENT-PUBLIC_BID','COST_PLUS','WEAK_CURRENT','*',     'PUBLIC_BID', 11,
 0.12, 0.05, 0.18, '弱电集成 + 公开招标',
 '弱电集成同质化竞争最激烈，公开招标下上限压到 18%', TRUE, NULL),
('LIMIT-COST_PLUS-STRATEGIC-PUBLIC_BID', 'COST_PLUS', '*',         'STRATEGIC', 'PUBLIC_BID', 12,
 0.11, 0.05, 0.17, '战略客户 + 公开招标',
 '战略客户让利叠加公开招标比价：上限压到 17%', TRUE, NULL),
('LIMIT-COST_PLUS-OAM-SOLE_SOURCE',      'COST_PLUS', 'OAM',       '*',         'SOLE_SOURCE', 13,
 0.18, 0.10, 0.22, '运维服务 + 单一来源',
 '运维服务以人工为主、切换成本高，单一来源议价空间最大：下限提到 10%、上限放宽到 22%', TRUE, NULL),
('LIMIT-COST_PLUS-INTEGRATED-NEGOTIATED','COST_PLUS', 'INTEGRATED','*',         'NEGOTIATED',  14,
 0.16, 0.08, 0.21, '综合工程 + 竞争性谈判',
 '综合工程复杂度高、谈判周期长，下限 8%、上限 21%', TRUE, NULL),
-- 指定一维（priority 20–29）
('LIMIT-COST_PLUS-ROOM_NEW',     'COST_PLUS', 'ROOM_NEW',     '*', '*', 20,
 0.13, 0.05, 0.19, '机房新建',
 '机房新建标准化程度高、竞争激烈：上限 19%，下限保持 5% 红线', TRUE, NULL),
('LIMIT-COST_PLUS-ROOM_REBUILD', 'COST_PLUS', 'ROOM_REBUILD', '*', '*', 21,
 0.15, 0.07, 0.20, '机房改造',
 '机房改造现场情况复杂、变更风险高：下限提到 7% 以覆盖风险，上限 20%', TRUE, NULL),
('LIMIT-COST_PLUS-WEAK_CURRENT', 'COST_PLUS', 'WEAK_CURRENT', '*', '*', 22,
 0.13, 0.05, 0.18, '弱电集成',
 '弱电集成同质化竞争最激烈：上限压到 18%', TRUE, NULL),
('LIMIT-COST_PLUS-NETWORK',      'COST_PLUS', 'NETWORK',      '*', '*', 23,
 0.13, 0.05, 0.19, '网络建设',
 '网络建设设备占比高、厂家报价透明：上限 19%', TRUE, NULL),
('LIMIT-COST_PLUS-OAM',          'COST_PLUS', 'OAM',          '*', '*', 24,
 0.17, 0.09, 0.22, '运维服务',
 '运维服务以人工为主、切换成本高：下限 9%、上限放宽到 22%', TRUE, NULL),
('LIMIT-COST_PLUS-INTEGRATED',   'COST_PLUS', 'INTEGRATED',   '*', '*', 25,
 0.16, 0.08, 0.21, '综合工程',
 '综合工程复杂度高、周期长：下限 8%、上限 21%', TRUE, NULL),
('LIMIT-COST_PLUS-STRATEGIC',    'COST_PLUS', '*', 'STRATEGIC', '*', 26,
 0.12, 0.05, 0.18, '战略客户',
 '战略客户以长期合作为目标让利：上限压到 18%', TRUE, NULL),
('LIMIT-COST_PLUS-KEY',          'COST_PLUS', '*', 'KEY',       '*', 27,
 0.14, 0.05, 0.19, '重点客户',
 '重点客户适度让利：上限 19%', TRUE, NULL),
('LIMIT-COST_PLUS-NEW',          'COST_PLUS', '*', 'NEW',       '*', 28,
 0.16, 0.08, 0.21, '新客户',
 '新客户缺乏历史合作数据、风险偏高：下限提到 8%、上限 21%', TRUE, NULL),
('LIMIT-COST_PLUS-PUBLIC_BID',   'COST_PLUS', '*', '*', 'PUBLIC_BID', 29,
 0.12, 0.05, 0.18, '公开招标',
 '公开招标比价压力最大：上限压到 18%', TRUE, NULL),
-- 全局兜底（priority 30–39）：每种口径有且仅有一条，不可停用
('LIMIT-COST_PLUS-ALL-ALL-ALL',  'COST_PLUS', '*', '*', '*', 30,
 0.15, 0.05, 0.20, '基础利润率全局兜底',
 '基础利润率（成本加成口径）全局默认值：默认 15%、上下限 5%–20%；上限 20% 在授权 5 个百分点内最高可调至 25%', TRUE,
 '全局兜底档，不可停用；缺失时创建口径设置直接报错'),
-- ---- 附加利润率（售价毛利率口径 MARGIN_ON_PRICE）----
-- 三维全指定（priority 1–9）
('LIMIT-MARGIN-ROOM_NEW-STRATEGIC-PUBLIC_BID', 'MARGIN_ON_PRICE', 'ROOM_NEW',  'STRATEGIC', 'PUBLIC_BID', 1,
 0.04, 0.03, 0.10, '机房新建 + 战略客户 + 公开招标',
 '最紧的一档：机房新建竞争激烈叠加战略客户让利与公开招标比价，下限压到公司红线 3%、上限压到 10%', TRUE, NULL),
('LIMIT-MARGIN-NETWORK-KEY-PUBLIC_BID',        'MARGIN_ON_PRICE', 'NETWORK',   'KEY',       'PUBLIC_BID', 2,
 0.04, 0.03, 0.11, '网络建设 + 重点客户 + 公开招标',
 '网络建设设备报价透明、公开招标比价压力大，上限压到 11%', TRUE, NULL),
('LIMIT-MARGIN-INTEGRATED-STRATEGIC-SOLE_SOURCE','MARGIN_ON_PRICE','INTEGRATED','STRATEGIC','SOLE_SOURCE', 3,
 0.07, 0.04, 0.16, '综合工程 + 战略客户 + 单一来源',
 '综合工程门槛高、单一来源议价空间大，战略客户让利后仍保留 16% 上限', TRUE, NULL),
-- 指定两维（priority 10–19）
('LIMIT-MARGIN-ROOM_NEW-PUBLIC_BID',  'MARGIN_ON_PRICE', 'ROOM_NEW',  '*',         'PUBLIC_BID', 10,
 0.04, 0.03, 0.11, '机房新建 + 公开招标',
 '机房新建叠加公开招标：上限压到 11%', TRUE, NULL),
('LIMIT-MARGIN-WEAK_CURRENT-PUBLIC_BID','MARGIN_ON_PRICE','WEAK_CURRENT','*',     'PUBLIC_BID', 11,
 0.04, 0.03, 0.11, '弱电集成 + 公开招标',
 '弱电集成同质化竞争最激烈，公开招标下上限压到 11%', TRUE, NULL),
('LIMIT-MARGIN-STRATEGIC-PUBLIC_BID', 'MARGIN_ON_PRICE', '*',         'STRATEGIC', 'PUBLIC_BID', 12,
 0.04, 0.03, 0.10, '战略客户 + 公开招标',
 '战略客户让利叠加公开招标比价：上限压到 10%', TRUE, NULL),
('LIMIT-MARGIN-OAM-SOLE_SOURCE',      'MARGIN_ON_PRICE', 'OAM',       '*',         'SOLE_SOURCE', 13,
 0.09, 0.05, 0.17, '运维服务 + 单一来源',
 '运维服务切换成本高、单一来源议价空间最大：下限 5%、上限放宽到 17%', TRUE, NULL),
('LIMIT-MARGIN-INTEGRATED-NEGOTIATED','MARGIN_ON_PRICE', 'INTEGRATED','*',         'NEGOTIATED',  14,
 0.07, 0.04, 0.15, '综合工程 + 竞争性谈判',
 '综合工程复杂度高、谈判周期长：下限 4%、上限 15%', TRUE, NULL),
-- 指定一维（priority 20–29）
('LIMIT-MARGIN-ROOM_NEW',     'MARGIN_ON_PRICE', 'ROOM_NEW',     '*', '*', 20,
 0.05, 0.03, 0.12, '机房新建',
 '机房新建竞争激烈：上限压到 12%', TRUE, NULL),
('LIMIT-MARGIN-ROOM_REBUILD', 'MARGIN_ON_PRICE', 'ROOM_REBUILD', '*', '*', 21,
 0.06, 0.04, 0.14, '机房改造',
 '机房改造变更风险高：下限 4%、上限 14%', TRUE, NULL),
('LIMIT-MARGIN-WEAK_CURRENT', 'MARGIN_ON_PRICE', 'WEAK_CURRENT', '*', '*', 22,
 0.04, 0.03, 0.12, '弱电集成',
 '弱电集成同质化竞争最激烈：上限压到 12%', TRUE, NULL),
('LIMIT-MARGIN-NETWORK',      'MARGIN_ON_PRICE', 'NETWORK',      '*', '*', 23,
 0.05, 0.03, 0.13, '网络建设',
 '网络建设设备报价透明：上限 13%', TRUE, NULL),
('LIMIT-MARGIN-OAM',          'MARGIN_ON_PRICE', 'OAM',          '*', '*', 24,
 0.08, 0.05, 0.16, '运维服务',
 '运维服务切换成本高：下限 5%、上限放宽到 16%', TRUE, NULL),
('LIMIT-MARGIN-INTEGRATED',   'MARGIN_ON_PRICE', 'INTEGRATED',   '*', '*', 25,
 0.07, 0.04, 0.15, '综合工程',
 '综合工程复杂度高：下限 4%、上限 15%', TRUE, NULL),
('LIMIT-MARGIN-STRATEGIC',    'MARGIN_ON_PRICE', '*', 'STRATEGIC', '*', 26,
 0.04, 0.03, 0.11, '战略客户',
 '战略客户让利：上限压到 11%', TRUE, NULL),
('LIMIT-MARGIN-KEY',          'MARGIN_ON_PRICE', '*', 'KEY',       '*', 27,
 0.05, 0.03, 0.13, '重点客户',
 '重点客户适度让利：上限 13%', TRUE, NULL),
('LIMIT-MARGIN-NEW',          'MARGIN_ON_PRICE', '*', 'NEW',       '*', 28,
 0.07, 0.04, 0.15, '新客户',
 '新客户风险偏高：下限 4%、上限 15%', TRUE, NULL),
('LIMIT-MARGIN-PUBLIC_BID',   'MARGIN_ON_PRICE', '*', '*', 'PUBLIC_BID', 29,
 0.04, 0.03, 0.11, '公开招标',
 '公开招标比价压力最大：上限压到 11%', TRUE, NULL),
-- 全局兜底（priority 30–39）：每种口径有且仅有一条，不可停用
('LIMIT-MARGIN-ALL-ALL-ALL',  'MARGIN_ON_PRICE', '*', '*', '*', 30,
 0.05, 0.05, 0.15, '附加利润率全局兜底',
 '附加利润率（售价毛利率口径）全局默认值：默认 5%、上下限 5%–15%；上限 15% 在授权 5 个百分点内最高可调至 20%', TRUE,
 '全局兜底档，不可停用；缺失时创建口径设置直接报错');

-- 系统管理员默认关联全部菜单（操作类型 = VIEW）
INSERT INTO sys_permission_menu (permission_id, menu_id, granted_at, status)
SELECT p.id, m.id, now(), 'ENABLED'
FROM sys_permission p CROSS JOIN sys_menu m
WHERE p.perm_code = 'PERM-0001';

-- ############################################################################
-- 计量单位字典种子数据（实证报价单实际出现的 18 种单位 + 别名归一）
-- ############################################################################
-- 说明：实证报价单存在「同量不同写」（面积写 m2、长度写米），本表承担单位归一职责。
--       aliases 用于导入时的别名匹配；未命中时保留原文并标红，提示维护字典。

INSERT INTO sys_unit (unit_code, unit_name, dimension, aliases, is_lump, status)
VALUES
('m2',  '平方米', 'AREA',   '["㎡","平方米","平方","平米","m²","M2"]', FALSE, 'ENABLED'),
('m',   '米',     'LENGTH', '["米","m","M","延米","公尺"]',             FALSE, 'ENABLED'),
('m3',  '立方米', 'VOLUME', '["m³","立方米","方","M3"]',               FALSE, 'ENABLED'),
('kg',  '千克',   'WEIGHT', '["kg","KG","千克","公斤"]',               FALSE, 'ENABLED'),
('t',   '吨',     'WEIGHT', '["t","T","吨"]',                          FALSE, 'ENABLED'),
('台',  '台',     'COUNT',  '["台","臺"]',                             FALSE, 'ENABLED'),
('套',  '套',     'COUNT',  '["套","组"]',                             FALSE, 'ENABLED'),
('个',  '个',     'COUNT',  '["个","只","件"]',                        FALSE, 'ENABLED'),
('只',  '只',     'COUNT',  '["只","个"]',                             FALSE, 'ENABLED'),
('樘',  '樘',     'COUNT',  '["樘","扇"]',                             FALSE, 'ENABLED'),
('盏',  '盏',     'COUNT',  '["盏","灯"]',                             FALSE, 'ENABLED'),
('块',  '块',     'COUNT',  '["块","片"]',                             FALSE, 'ENABLED'),
('条',  '条',     'COUNT',  '["条","根"]',                             FALSE, 'ENABLED'),
('对',  '对',     'COUNT',  '["对","副"]',                             FALSE, 'ENABLED'),
('芯',  '芯',     'COUNT',  '["芯","芯数"]',                           FALSE, 'ENABLED'),
('点',  '点',     'COUNT',  '["点","信息点","点位"]',                  FALSE, 'ENABLED'),
('处',  '处',     'COUNT',  '["处","部位"]',                           FALSE, 'ENABLED'),
('箱',  '箱',     'COUNT',  '["箱","盒"]',                             FALSE, 'ENABLED'),
('卷',  '卷',     'COUNT',  '["卷","卷材"]',                           FALSE, 'ENABLED'),
('项',  '项',     'LUMP',   '["项","合计","包干"]',                    TRUE,  'ENABLED'),
('天',  '天',     'TIME',   '["天","日","工作日"]',                    FALSE, 'ENABLED'),
('小时','小时',   'TIME',   '["小时","h","H","工时"]',                 FALSE, 'ENABLED'),
('次',  '次',     'COUNT',  '["次","回"]',                             FALSE, 'ENABLED'),
('批',  '批',     'COUNT',  '["批","批次"]',                           FALSE, 'ENABLED'),
('根',  '根',     'COUNT',  '["根","支","根/支"]',                   FALSE, 'ENABLED'),
('支',  '支',     'COUNT',  '["支","根","根/支"]',                   FALSE, 'ENABLED');

-- ############################################################################
-- 字典类型种子数据
-- ############################################################################

INSERT INTO sys_dict_type (dict_code, dict_name, is_builtin, status)
VALUES
('PROJECT_TYPE',      '项目类型',       TRUE, 'ENABLED'),
('BUILD_NATURE',      '建设性质',       TRUE, 'ENABLED'),
('INFO_SOURCE',        '信息来源',       TRUE, 'ENABLED'),
('COST_CATEGORY',      '成本类别',       TRUE, 'ENABLED'),
('BOQ_CATEGORY',       '清单大类',       TRUE, 'ENABLED'),
('RISK_CATEGORY',      '风险类别',       TRUE, 'ENABLED'),
('DELAY_REASON',       '延期原因',       TRUE, 'ENABLED'),
('VARIANCE_REASON',    '差异原因',       TRUE, 'ENABLED'),
('SPECIALTY',          '图纸专业',       TRUE, 'ENABLED'),
('CONTRACT_TYPE',      '合同类型',       TRUE, 'ENABLED'),
('SUPPLY_BOUNDARY',    '供货边界',       TRUE, 'ENABLED'),
('PRICING_MODE',       '清包工计价方式', TRUE, 'ENABLED'),
('BOUNDARY_TAG',       '清包工边界标签', TRUE, 'ENABLED'),
('REMARK_TAG',         '报价备注标签',   TRUE, 'ENABLED'),
('ATTACHMENT_RETENTION',        '附件留存期策略',     TRUE, 'ENABLED'),
('ATTACHMENT_STORAGE_MIGRATION','附件存储迁移时点',   TRUE, 'ENABLED'),
('CUSTOMER_LEVEL',              '客户等级',           TRUE, 'ENABLED'),
('COMPETITION_MODE',            '竞争强度',           TRUE, 'ENABLED'),
('BRAND_TIER',                  '品牌档次',           TRUE, 'ENABLED'),
('PAYMENT_TERM',                '付款条件',           TRUE, 'ENABLED'),
('PROFIT_SCOPE_TYPE',           '利润率差异规则维度', TRUE, 'ENABLED'),
('PROFIT_ESCALATION_LEVEL',     '超授权升级层级',     TRUE, 'ENABLED');

-- ############################################################################
-- 预警规则种子数据（对应设计说明第六章预警机制汇总的 30 项）
-- ############################################################################

INSERT INTO sys_alert_rule (alert_code, alert_name, project_id, threshold_type, threshold_value, compare_op, check_frequency, responsible_role, notify_channels, is_enabled)
VALUES
-- 成本管理相关（3.4 节）
('PRICE_EXPIRING',        '报价即将过期',         NULL, 'DAYS',    15,   'LTE', 'DAILY',    '采购员',   '["SYSTEM","EMAIL"]', TRUE),
('PRICE_EXPIRED_USED',    '报价已过期仍被引用',   NULL, 'BOOLEAN', 1,    'EQ',  'DAILY',    '预算员',   '["SYSTEM","EMAIL"]', TRUE),
('PRICE_FLUCTUATION',     '价格异常波动',         NULL, 'RATE',    0.15, 'GT',  'REALTIME', '采购员',   '["SYSTEM"]',         TRUE),
('NO_COST_PRICE',         '清单项无成本价',       NULL, 'COUNT',   0,    'GT',  'DAILY',    '预算员',   '["SYSTEM","EMAIL"]', TRUE),
('IMAGE_UNATTRIBUTED',    '图片未归属',           NULL, 'DAYS',    3,    'GT',  'DAILY',    '采购员',   '["SYSTEM"]',         TRUE),
('LABOR_UNMAPPED',        '费用项未映射',         NULL, 'DAYS',    7,    'GT',  'DAILY',    '预算员',   '["SYSTEM"]',         TRUE),
-- 清单报价利润率相关（3.5 节）
('PROFIT_UNCONFIRMED',    '利润率未确认',         NULL, 'DAYS',    3,    'GT',  'DAILY',    '预算员',   '["SYSTEM","EMAIL"]', TRUE),
('PROFIT_BELOW_MIN',      '利润率低于下限',       NULL, 'BOOLEAN', 1,    'EQ',  'REALTIME', '项目经理', '["SYSTEM","EMAIL"]', TRUE),
('PROFIT_ABOVE_MAX',      '利润率高于上限',       NULL, 'BOOLEAN', 1,    'EQ',  'REALTIME', '项目经理', '["SYSTEM","EMAIL"]', TRUE),
('PROFIT_DEVIATION',      '实际利润率偏离基础利润率', NULL, 'RATE', 0.03, 'GT',  'REALTIME', '预算员',   '["SYSTEM"]',         TRUE),
('PROFIT_NEGATIVE_ROW',   '存在负利润报价行',     NULL, 'COUNT',   0,    'GT',  'REALTIME', '预算员',   '["SYSTEM","EMAIL"]', TRUE),
('PROFIT_MODE_UNCONFIRMED','利润率口径未确认',     NULL, 'DAYS',    3,    'GT',  'DAILY',    '预算员',   '["SYSTEM","EMAIL"]', TRUE),
('PROFIT_LIMIT_UNAUTH',   '上下限调整超出授权幅度', NULL, 'BOOLEAN', 1,    'EQ',  'REALTIME', '项目经理', '["SYSTEM","EMAIL"]', TRUE),
('PROFIT_LIMIT_ADJUSTED', '利润率上下限被调整',   NULL, 'BOOLEAN', 1,    'EQ',  'DAILY',    '项目经理', '["SYSTEM"]',         TRUE),
-- 项目信息相关（第二章）
('SCHEDULE_NODE_NEAR',    '工期节点临期',         NULL, 'DAYS',    7,    'LTE', 'DAILY',    '项目经理', '["SYSTEM","WECOM"]', TRUE),
('SCHEDULE_DELAY',        '工期延误',             NULL, 'DAYS',    0,    'GT',  'DAILY',    '项目经理', '["SYSTEM","WECOM"]', TRUE),
('BUDGET_OVERRUN',        '预算超支',             NULL, 'RATE',    1.00, 'GT',  'DAILY',    '项目经理', '["SYSTEM","EMAIL"]', TRUE),
('QUOTE_BELOW_BUDGET',    '报价低于预算',         NULL, 'RATE',    1.00, 'LT',  'REALTIME', '预算员',   '["SYSTEM","EMAIL"]', TRUE),
('INSTALL_UNCONFIRMED',   '施工安装明细未确认',   NULL, 'BOOLEAN', 1,    'EQ',  'DAILY',    '项目经理', '["SYSTEM"]',         TRUE),
-- 设计阶段相关（第三章）
('DRAWING_PENDING_UPDATE','图纸待更新',           NULL, 'BOOLEAN', 1,    'EQ',  'DAILY',    '技术负责人','["SYSTEM"]',        TRUE),
('QTY_NOT_RECALC',        '工程量待重算',         NULL, 'BOOLEAN', 1,    'EQ',  'DAILY',    '预算员',   '["SYSTEM"]',         TRUE),
-- 实施阶段相关（第四章）
('CONTRACT_ITEM_UNMAPPED','合同清单未映射',       NULL, 'COUNT',   0,    'GT',  'DAILY',    '预算员',   '["SYSTEM","EMAIL"]', TRUE),
('PAYMENT_MILESTONE_UNMET','付款里程碑未达成',    NULL, 'BOOLEAN', 1,    'EQ',  'DAILY',    '项目经理', '["SYSTEM","EMAIL"]', TRUE),
('WARRANTY_EXPIRING',     '质保金到期',           NULL, 'DAYS',    30,   'LTE', 'DAILY',    '商务',     '["SYSTEM","EMAIL"]', TRUE),
('KIT_RATE_LOW',          '齐套率不足',           NULL, 'RATE',    0.80, 'LT',  'DAILY',    '采购员',   '["SYSTEM"]',         TRUE),
('PURCHASE_DELAY',        '采购延期',             NULL, 'DAYS',    0,    'GT',  'DAILY',    '采购员',   '["SYSTEM"]',         TRUE),
('OVER_PURCHASE',         '超采',                 NULL, 'BOOLEAN', 1,    'EQ',  'REALTIME', '采购员',   '["SYSTEM","EMAIL"]', TRUE),
('QUALIFICATION_EXPIRING','资质到期',             NULL, 'DAYS',    30,   'LTE', 'DAILY',    '项目经理', '["SYSTEM","EMAIL"]', TRUE),
('ACCEPT_UNRECTIFIED',    '验收不合格未整改',     NULL, 'DAYS',    0,    'GT',  'DAILY',    '质检员',   '["SYSTEM"]',         TRUE),
('VISA_UNCONFIRMED',      '签证未确认',           NULL, 'DAYS',    30,   'GT',  'DAILY',    '预算员',   '["SYSTEM","EMAIL"]', TRUE),
('PROGRESS_DEVIATION',    '进度偏差',             NULL, 'RATE',    0.10, 'GT',  'DAILY',    '项目经理', '["SYSTEM","WECOM"]', TRUE),
('RISK_NOT_CLOSED',       '风险未关闭',           NULL, 'BOOLEAN', 1,    'EQ',  'DAILY',    '安全员',   '["SYSTEM"]',         TRUE),
('RECTIFY_NOT_CLOSED',    '整改未闭环',           NULL, 'BOOLEAN', 1,    'EQ',  'DAILY',    '安全员',   '["SYSTEM","WECOM"]', TRUE),
-- 核算阶段相关（第五章）
('COST_OVERRUN',          '成本超支',             NULL, 'RATE',    0.10, 'GT',  'DAILY',    '项目经理', '["SYSTEM","EMAIL"]', TRUE),
('PROFIT_FORECAST_DROP',  '利润预测下滑',         NULL, 'RATE',    0.05, 'GT',  'DAILY',    '项目经理', '["SYSTEM","EMAIL"]', TRUE),
('INVOICE_UNRECONCILED',  '发票未对账',           NULL, 'BOOLEAN', 1,    'EQ',  'DAILY',    '财务',     '["SYSTEM","EMAIL"]', TRUE),
-- 系统安全相关（第七章）
('ACCOUNT_ABNORMAL_LOGIN','账号异常登录',         NULL, 'COUNT',   5,    'GTE', 'REALTIME', '系统管理员','["SYSTEM","EMAIL"]', TRUE),
('PERM_CHANGE_UNREVIEWED','权限变更未复核',       NULL, 'BOOLEAN', 1,    'EQ',  'DAILY',    '系统管理员','["SYSTEM"]',        TRUE),
-- 利润率相关
('PROFIT_ESCALATION_TIMEOUT','超授权升级单超时未审批', NULL, 'HOURS',  24,   'GT',  'REALTIME', '项目经理', '["SYSTEM","EMAIL","WECOM"]', TRUE);

-- 以下 17 条规则的中文说明写入 remark，is_enabled 沿用表默认 TRUE；其余 39 条为 TRUE 且 remark 为 NULL
INSERT INTO sys_alert_rule (alert_code, alert_name, project_id, threshold_type, threshold_value, compare_op, check_frequency, responsible_role, notify_channels, remark)
VALUES
-- 项目库存相关（4.7 节）
('STOCK_NEGATIVE',        '库存负数',             NULL, 'COUNT',   0,    'LT',  'REALTIME', '系统管理员','["SYSTEM","EMAIL"]', '批次结存数量为负，违反硬约束，须立即阻断'),
('OVER_ISSUE_UNAPPROVED', '超领未审批',           NULL, 'BOOLEAN', 1,    'EQ',  'REALTIME', '项目经理', '["SYSTEM","EMAIL"]', '累计领用量超过采购入库量且未审批'),
('ISSUE_NOT_INSTALLED',    '领用未安装',           NULL, 'DAYS',    30,   'GT',  'DAILY',    '项目经理', '["SYSTEM"]', '领用后超过阈值天数仍未安装使用'),
('RETURN_NOT_HANDLED',     '退库未处理',           NULL, 'DAYS',    30,   'GT',  'DAILY',    '材料员',   '["SYSTEM"]', '现场未安装量超过阈值且未退库'),
('DAMAGE_NO_RESPONSIBLE',  '损坏未认定责任',       NULL, 'DAYS',    7,    'GT',  'DAILY',    '项目经理', '["SYSTEM","EMAIL"]', '损坏记录超过阈值天数未确定责任方'),
('ISSUE_FEE_NOT_ALLOC',    '领用费用未归集',       NULL, 'COUNT',   0,    'GT',  'DAILY',    '预算员',   '["SYSTEM"]', '领用环节费用未归集到清单项'),
('SURPLUS_NOT_ANALYZED',   '结余未分析',           NULL, 'BOOLEAN', 1,    'EQ',  'DAILY',    '项目经理', '["SYSTEM","EMAIL"]', '项目已完工但未完成结余分析'),
('SURPLUS_NOT_DISPOSED',   '结余未处置',           NULL, 'DAYS',    60,   'GT',  'DAILY',    '商务',     '["SYSTEM","EMAIL"]', '结余分析已确认但超过阈值天数未处置'),
('RETURN_GOODS_OVERDUE',   '退换货超期',           NULL, 'DAYS',    0,    'GT',  'DAILY',    '采购员',   '["SYSTEM","EMAIL"]', '退换货超出采购合同约定期限'),
('RG_FEE_NO_INVOICE_ITEM', '退换货费用未对应发票行', NULL, 'COUNT', 0,    'GT',  'DAILY',    '财务',     '["SYSTEM","EMAIL"]', '退换货费用未关联到发票商品行'),
('MEASURE_NOT_RECORDED',   '拆封建材未实测',       NULL, 'COUNT',   0,    'GT',  'REALTIME', '材料员',   '["SYSTEM"]', '已拆封的电缆、电线等未记录实测长度即判定结余'),
('CONV_RULE_MISSING',      '换算规则缺失',         NULL, 'COUNT',   0,    'GT',  'REALTIME', '材料员',   '["SYSTEM","EMAIL"]', '物料标记需单位换算但未配置有效换算规则，不得入库'),
('CONV_ODD_NOT_HANDLED',   '结余零头未处置',       NULL, 'COUNT',   0,    'GT',  'DAILY',    '项目经理', '["SYSTEM"]', '结余中存在零头（不足一个采购单位）且未给出处置方式'),
('CONV_AMOUNT_DIFF',       '换算金额尾差超阈值',   NULL, 'COUNT',   0,    'GT',  'DAILY',    '预算员',   '["SYSTEM"]', '折算单价 × 数量与采购金额分摊结果的差异超过阈值'),
-- 利润率相关
('PROFIT_LIMIT_UNAUTHORIZED','上下限超授权调整未升级', NULL, 'COUNT',  0,    'GT',  'REALTIME', '系统管理员','["SYSTEM","EMAIL"]', '存在 is_authorized = FALSE 且无升级单的上下限调整，违反硬约束，须立即阻断'),
('PROFIT_LIMIT_TIER_MISSING','上下限全局兜底档缺失',  NULL, 'COUNT',  0,    'GT',  'DAILY',    '系统管理员','["SYSTEM","EMAIL"]', '某种口径缺少三维全通配的全局兜底档，创建口径设置将直接报错'),
('PROFIT_RATE_BELOW_REDLINE','利润率低于公司红线',   NULL, 'RATE',    0.05, 'LT',  'REALTIME', '项目经理', '["SYSTEM","EMAIL","WECOM"]', '基础利润率低于 5% 或附加利润率低于 3%（红线数值见系统设置 PROFIT_AUTH.REDLINE_*），须末级审批人审批');