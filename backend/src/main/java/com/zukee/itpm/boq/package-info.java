/**
 * 模块四（下）：清单报价——清单项、利润率策略、报价编制与快照（boq_ 前缀）。
 *
 * <p>报价按「成本 ×（1 + 基础利润率 + 附加利润率）」线性叠加，甲供材两项利润率均为零且
 * {@code SUPPLY_BOUNDARY} 优先级固定为 5；4 维度差异规则（BRAND_TIER / PAYMENT_TERM /
 * COMPETITION_MODE / CUSTOMER_LEVEL）、上下限分档取档、超授权升级审批
 * （{@code boq_profit_escalation} / {@code _rule} / {@code _step}）与冻结快照在本模块闭环；
 * POI 导出明细版与综合版 xlsx，成本列按权限裁剪并导出留痕。
 *
 * <p>边界：升级层级数、审批角色、每级时限与公司红线取自 system 模块 {@code sys_setting} 的
 * PROFIT_AUTH 配置，不硬编码；清单项编码作为合同、采购、施工与库存归集锚点；
 * 成本与利润字段在服务端裁剪，综合版响应不出现成本、利润与利润率字段。
 */
package com.zukee.itpm.boq;
