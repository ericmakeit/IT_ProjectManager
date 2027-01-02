import type { Component } from 'vue'
import type { RouteRecordNormalized, RouteRecordRaw } from 'vue-router'
import type { BackendMenu } from '@/types/menu'
import type { ComponentLoader } from '@/router/registry'

const MENU_PATH_PATTERN = /^\/[a-z0-9-]+(?:\/[a-z0-9-]+)*$/

/** 静态框架路由保留名与路径，动态菜单不得覆盖 */
const RESERVED_ROUTE_NAMES = new Set(['root', 'login', 'style-guide', 'not-found'])
const RESERVED_ROUTE_PATHS = new Set(['/', '/login', '/style-guide'])

export interface DynamicRouteMeta {
  title: string
  menuNo: number | string
  permCode?: string | null
  kind: 'DIR' | 'MENU'
  dynamic: true
}

declare module 'vue-router' {
  interface RouteMeta extends Partial<DynamicRouteMeta> {
    requiresAuth?: boolean
  }
}

export interface DynamicRouteOptions {
  menus: BackendMenu[]
  componentWhitelist: Readonly<Record<string, ComponentLoader>>
  layoutComponent: Component
  onRejected?: (menu: BackendMenu, reason: string) => void
}

function isVisible(isShow: number | boolean): boolean {
  return isShow === 1 || isShow === true
}

function normalizeParentNo(value: number | string): string {
  return String(value)
}

function childrenOf(menus: BackendMenu[], parentNo: string): BackendMenu[] {
  return menus
    .filter((menu) => normalizeParentNo(menu.parentNo) === parentNo)
    .sort((a, b) => a.sortNo - b.sortNo)
}

function relativePath(parentPath: string, childPath: string): string | null {
  const prefix = `${parentPath}/`
  if (!childPath.startsWith(prefix)) return null
  return childPath.slice(prefix.length)
}

/**
 * 仅依据后端下发菜单 + 合法组件白名单构建路由记录。
 * 未登记组件、停用/隐藏菜单、非法路径的分支一律不注册，避免产生可访问的空壳入口。
 */
export function buildDynamicRoutes(options: DynamicRouteOptions): RouteRecordRaw[] {
  const { menus, componentWhitelist, layoutComponent, onRejected } = options
  const rejected = (menu: BackendMenu, reason: string): void => {
    onRejected?.(menu, reason)
    if (import.meta.env.DEV) {
      console.warn(`[router] 跳过菜单 ${menu.menuNo} ${menu.menuTitle}：${reason}`)
    }
  }

  const usable = menus.filter((menu) => {
    if (menu.menuType === 'BUTTON') return false
    if (menu.status === 'DISABLED') {
      rejected(menu, '菜单已停用')
      return false
    }
    if (!isVisible(menu.isShow)) {
      rejected(menu, '菜单隐藏')
      return false
    }
    if (!MENU_PATH_PATTERN.test(menu.menuPath)) {
      rejected(menu, '路由路径不合法')
      return false
    }
    return true
  })

  const usedNames = new Set<string>(RESERVED_ROUTE_NAMES)
  const uniqueName = (preferred: string | null | undefined, fallback: string): string => {
    const base = preferred && !usedNames.has(preferred) ? preferred : fallback
    let name = base
    let suffix = 2
    while (usedNames.has(name)) {
      name = `${base}-${suffix++}`
    }
    usedNames.add(name)
    return name
  }

  const buildChildren = (
    parent: BackendMenu,
    ancestors: Set<string>,
  ): RouteRecordRaw[] => {
    const result: RouteRecordRaw[] = []
    for (const child of childrenOf(usable, normalizeParentNo(parent.menuNo))) {
      const branchId = normalizeParentNo(child.menuNo)
      if (ancestors.has(branchId)) {
        rejected(child, '检测到循环父子引用')
        continue
      }
      const rel = relativePath(parent.menuPath, child.menuPath)
      if (!rel) {
        rejected(child, '子菜单路径未以父级路径为前缀')
        continue
      }
      const nextAncestors = new Set(ancestors)
      nextAncestors.add(branchId)
      const descendants = buildChildren(child, nextAncestors)

      if (child.menuType === 'DIR') {
        if (descendants.length === 0) continue
        if (RESERVED_ROUTE_PATHS.has(child.menuPath)) {
          rejected(child, '路由路径与静态页面冲突')
          continue
        }
        result.push({
          path: rel,
          name: uniqueName(child.menuName, `dir-${child.menuNo}`),
          meta: {
            title: child.menuTitle,
            menuNo: child.menuNo,
            kind: 'DIR',
            dynamic: true,
            requiresAuth: true,
          },
          children: descendants,
        })
        continue
      }

      const fullPath = `${parent.menuPath}/${rel}`
      if (RESERVED_ROUTE_PATHS.has(fullPath)) {
        rejected(child, '路由路径与静态页面冲突')
        continue
      }

      const componentPath = child.componentPath
      const loader =
        componentPath && Object.prototype.hasOwnProperty.call(componentWhitelist, componentPath)
          ? componentWhitelist[componentPath]
          : undefined
      if (!componentPath || !loader) {
        rejected(child, `组件不在合法白名单内：${componentPath ?? '(空)'}`)
        continue
      }

      result.push({
        path: rel,
        name: uniqueName(child.menuName, `menu-${child.menuNo}`),
        component: loader,
        meta: {
          title: child.menuTitle,
          menuNo: child.menuNo,
          permCode: child.permCode,
          kind: 'MENU',
          dynamic: true,
          requiresAuth: true,
        },
      })
    }
    return result
  }

  const roots: RouteRecordRaw[] = []
  for (const root of childrenOf(usable, '0')) {
    if (RESERVED_ROUTE_PATHS.has(root.menuPath)) {
      rejected(root, '路由路径与静态页面冲突')
      continue
    }
    const descendants = buildChildren(root, new Set([normalizeParentNo(root.menuNo)]))
    if (descendants.length === 0) {
      rejected(root, '无已实现的合法子页面')
      continue
    }
    roots.push({
      path: root.menuPath,
      name: uniqueName(root.menuName, `dir-${root.menuNo}`),
      component: layoutComponent,
      meta: {
        title: root.menuTitle,
        menuNo: root.menuNo,
        kind: 'DIR',
        dynamic: true,
        requiresAuth: true,
      },
      children: descendants,
    })
  }

  return roots
}

/** 移除此前注册的动态路由并刷新路由表 */
export function resetDynamicRoutes(router: {
  getRoutes: () => RouteRecordNormalized[]
  removeRoute: (name: string) => void
}): void {
  for (const route of router.getRoutes()) {
    if (route.meta?.dynamic && typeof route.name === 'string') {
      router.removeRoute(route.name)
    }
  }
}
