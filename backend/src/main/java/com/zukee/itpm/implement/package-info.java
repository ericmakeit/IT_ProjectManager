/**
 * 模块五：实施阶段——合同、采购、施工、组织、进度、安全（pm_ 前缀中属本模块的 25 张表）。
 *
 * <p>以清单项编码贯穿合同、采购与施工；采购到货验收合格量是项目库存的入库来源，
 * 施工验收记录提供安装使用量，供 inventory 领用与 finance 成本归集使用。
 *
 * <p>边界：领用单与领用明细两表 {@code pm_stock_issue} / {@code pm_stock_issue_item}
 * 已由本模块移入 inventory 模块（移表不改名）；采购到货只能通过库存入库服务推入库存，
 * 不得直接 INSERT {@code inv_stock}；禁止跨模块直接写对方表。
 */
package com.zukee.itpm.implement;
