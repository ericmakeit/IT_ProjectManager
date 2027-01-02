/**
 * 模块一：用户与权限、系统支撑、系统设置、预警、备份记录（sys_ 前缀，19 张表）。
 *
 * <p>承载认证授权（登录签发 JWT、菜单与按钮权限、data_scope 数据范围）、
 * 只追加审计日志 {@code sys_audit_log}、字典与计量单位、系统设置
 * {@code sys_setting} / {@code sys_setting_log} 及预警规则 {@code sys_alert_rule} / {@code sys_alert}；
 * 利润率授权规则（PROFIT_AUTH）与升级层级、审批角色、公司红线由本模块配置，供 boq 模块按配置取用。
 *
 * <p>边界：备份记录表 {@code sys_backup_record} 由 backup 模块写入与授权下载留痕；
 * 库存类「库存负数」「超领未审批」「换算规则缺失」等 REALTIME 预警由 inventory 业务动作同步判定并阻断；
 * 成本与利润字段在服务端按权限裁剪，不依赖前端隐藏。
 */
package com.zukee.itpm.system;
