import type { Component } from 'vue'

export type ComponentLoader = () => Promise<{ default: Component } | Component>

/**
 * 后端 sys_menu.component_path → 前端组件加载器白名单。
 *
 * 动态路由只接受此处登记过的组件路径，禁止直接 import(backendPath)，
 * 以防后端数据或中间人注入任意模块路径。业务页面在后续阶段实现后逐个登记；
 * 阶段 0 不登记任何业务组件，也不硬编码业务菜单。
 */
export const COMPONENT_WHITELIST: Readonly<Record<string, ComponentLoader>> =
  Object.freeze({})
