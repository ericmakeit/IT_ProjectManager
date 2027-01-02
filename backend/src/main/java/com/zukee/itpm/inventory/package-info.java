/**
 * 模块七：项目库存管理与单位换算（19 张表：16 张 inv_ 表 + pm_stock_issue / pm_stock_issue_item + fin_invoice_item）。
 *
 * <p>覆盖物料与库位主数据、单位换算规则、库存台账与流水、入库、多次领用与领用费用、
 * 退库、结余分析与处置、跨项目调拨、退换货；库存与出入库一律按基本单位记账，
 * 换算系数入库时快照到批次，金额按「入库金额 × 数量占比」分摊，禁止用折算单价 × 数量重算；
 * 结存表 {@code inv_stock} 与流水表 {@code inv_stock_ledger} 成对写入同一事务，结存非负且可由流水完整推算。
 *
 * <p>边界三条硬约束：禁止跨模块写表（台账只能由本模块出入库服务改写）；
 * 结存只读（其他模块读库存一律查 {@code inv_stock} 或 {@code inv_stock_ledger}）；
 * 移表不改名（领用两表保留 pm_ 前缀与原表名）。库存负数、超领未审批、换算规则缺失等
 * REALTIME 预警须在业务动作内同步判定并阻断。
 */
package com.zukee.itpm.inventory;
