# 基线来源

- 源文件名：`IT项目管理系统_数据表迁移.sql`
- 源文件 SHA256：`0fff677991e0573ee39cbac1508a334114f4c31664d70b590bd45f2d7fab0ee6`
- 生成文件：`V1__baseline.sql`
- 生成文件 SHA256：`21098cfc0d85ca14c7b86a4196e99813134de4f18a2d6c22a2e0c9a6743bb2d1`

# 差异说明

在 LF UTF-8 编码下原样保留源文件的全部表结构、字段、索引、外键、CHECK 约束、注释语义与种子数据，仅做以下三处执行障碍与信息脱敏修复：

1. 两处建表时前向引用的外键由内联声明移至文件末尾的「跨模块延迟外键约束」段，约束列、目标表与语义不变：
   - `sys_user_permission.user_id` → `sys_user.id`，命名约束 `fk_sys_user_permission_sys_user`；
   - `boq_profit_escalation_step.rule_id` → `boq_profit_escalation_rule.id`，命名约束 `fk_boq_profit_escalation_step_rule`。
2. 预警规则种子中最后 17 条误写入 `is_enabled` 布尔列的中文说明移入 `remark` 列，`is_enabled` 沿用表默认 `TRUE`；其余 39 条为 `TRUE` 且 `remark` 为 `NULL`，说明文本全部保留。
3. `sys_backup_record` 三处列 COMMENT 中的示例库名、主机地址与备份文件名替换为通用占位 `<db_name>`、`<db_host>`、`<db_name>_YYYYMMDD_HHMMSS.sql`。

对象规模核验：119 张业务表、2388 个字段、296 个显式索引、290 个外键、169 个 CHECK 约束。
