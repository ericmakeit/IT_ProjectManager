import { defineStore } from 'pinia'
import { computed, ref } from 'vue'
import type { Router } from 'vue-router'
import type { Component } from 'vue'
import type { PermissionPayload } from '@/types/menu'
import { buildDynamicRoutes, resetDynamicRoutes } from '@/router/dynamic'
import { COMPONENT_WHITELIST, type ComponentLoader } from '@/router/registry'
import { buildMenuTree, type MenuTreeNode } from '@/utils/menuTree'

/** 菜单、按钮权限码与动态路由状态；阶段 0 为空，等待阶段 1 后端下发 */
export const usePermissionStore = defineStore('permission', () => {
  const menus = ref<PermissionPayload['menus']>([])
  const permCodes = ref<string[]>([])
  const dataScope = ref<PermissionPayload['dataScope'] | null>(null)
  const routesRegistered = ref(false)

  const menuTree = computed<MenuTreeNode[]>(() => buildMenuTree(menus.value))
  const permCodeSet = computed(() => new Set(permCodes.value))

  function hasPerm(code: string): boolean {
    return permCodeSet.value.has(code)
  }

  function load(payload: PermissionPayload): void {
    menus.value = payload.menus ?? []
    const codes = new Set<string>(payload.permCodes ?? [])

    const menuByNo = new Map(menus.value.map((menu) => [String(menu.menuNo), menu]))
    const inactive = new Set<string>()
    for (const menu of menus.value) {
      if (menu.status === 'DISABLED' || !(menu.isShow === 1 || menu.isShow === true)) {
        inactive.add(String(menu.menuNo))
      }
    }

    const hasInactiveAncestor = (menu: PermissionPayload['menus'][number]): boolean => {
      const seen = new Set<string>([String(menu.menuNo)])
      let parentNo = String(menu.parentNo)
      while (parentNo !== '0' && !seen.has(parentNo)) {
        seen.add(parentNo)
        if (inactive.has(parentNo)) return true
        parentNo = String(menuByNo.get(parentNo)?.parentNo ?? '0')
      }
      return false
    }

    const activeMenuNos = new Set<string>()
    for (const menu of menus.value) {
      if (inactive.has(String(menu.menuNo)) || hasInactiveAncestor(menu)) continue
      activeMenuNos.add(String(menu.menuNo))
      if (menu.permCode) codes.add(menu.permCode)
    }

    for (const button of payload.buttons ?? []) {
      if (button.status === 'DISABLED') continue
      if (button.menuNo !== undefined && !activeMenuNos.has(String(button.menuNo))) continue
      if (button.permCode) codes.add(button.permCode)
    }

    permCodes.value = [...codes]
    dataScope.value = payload.dataScope ?? null
  }

  function registerRoutes(
    router: Router,
    layoutComponent: Component,
    whitelist: Readonly<Record<string, ComponentLoader>> = COMPONENT_WHITELIST,
  ): boolean {
    resetDynamicRoutes(router)
    const records = buildDynamicRoutes({
      menus: menus.value,
      componentWhitelist: whitelist,
      layoutComponent,
    })
    for (const record of records) {
      router.addRoute(record)
    }
    routesRegistered.value = records.length > 0
    return routesRegistered.value
  }

  function reset(router?: Router): void {
    menus.value = []
    permCodes.value = []
    dataScope.value = null
    routesRegistered.value = false
    if (router) resetDynamicRoutes(router)
  }

  return {
    menus,
    permCodes,
    dataScope,
    routesRegistered,
    menuTree,
    hasPerm,
    load,
    registerRoutes,
    reset,
  }
})
