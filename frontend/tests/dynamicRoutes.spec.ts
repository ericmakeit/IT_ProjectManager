import { createPinia, setActivePinia } from 'pinia'
import { describe, expect, it } from 'vitest'
import { defineComponent, h } from 'vue'
import { createMemoryHistory, createRouter } from 'vue-router'
import { buildDynamicRoutes, resetDynamicRoutes } from '@/router/dynamic'
import { usePermissionStore } from '@/stores/permission'
import type { BackendMenu } from '@/types/menu'
import type { ComponentLoader } from '@/router/registry'
import AppShell from '@/layouts/AppShell.vue'

const Dummy = defineComponent({ render: () => h('div', 'dummy') })
const whitelist: Record<string, ComponentLoader> = {
  'alpha/overview/index': async () => ({ default: Dummy }),
  'alpha/detail/index': async () => ({ default: Dummy }),
}

/** 合成通用菜单样本，仅用于验证动态注册机制，不代表业务菜单 */
const menus: BackendMenu[] = [
  { menuNo: 1, menuTitle: '目录一', menuName: 'Alpha', menuPath: '/alpha', parentNo: 0, sortNo: 10, isShow: 1, menuType: 'DIR' },
  { menuNo: 101, menuTitle: '概览', menuName: 'AlphaOverview', menuPath: '/alpha/overview', parentNo: 1, sortNo: 10, isShow: 1, menuType: 'MENU', componentPath: 'alpha/overview/index', permCode: 'alpha:overview:view' },
  { menuNo: 102, menuTitle: '详情', menuName: 'AlphaDetail', menuPath: '/alpha/detail', parentNo: 1, sortNo: 20, isShow: 1, menuType: 'MENU', componentPath: 'alpha/detail/index', permCode: 'alpha:detail:view' },
  { menuNo: 103, menuTitle: '未实现', menuName: 'AlphaMissing', menuPath: '/alpha/missing', parentNo: 1, sortNo: 30, isShow: 1, menuType: 'MENU', componentPath: 'alpha/missing/index' },
  { menuNo: 104, menuTitle: '隐藏项', menuName: 'AlphaHidden', menuPath: '/alpha/hidden', parentNo: 1, sortNo: 40, isShow: 0, menuType: 'MENU', componentPath: 'alpha/overview/index' },
  { menuNo: 105, menuTitle: '按钮权限', menuName: 'AlphaAdd', menuPath: '/alpha/add', parentNo: 1, sortNo: 50, isShow: 1, menuType: 'BUTTON', permCode: 'alpha:detail:add' },
  { menuNo: 106, menuTitle: '停用项', menuName: 'AlphaDisabled', menuPath: '/alpha/disabled', parentNo: 1, sortNo: 60, isShow: 1, status: 'DISABLED', menuType: 'MENU', componentPath: 'alpha/detail/index' },
  { menuNo: 107, menuTitle: '非法路径', menuName: 'AlphaBad', menuPath: '../alpha/evil', parentNo: 1, sortNo: 70, isShow: 1, menuType: 'MENU', componentPath: 'alpha/detail/index' },
]

describe('动态路由白名单注册', () => {
  it('仅注册后端下发且位于组件白名单内的菜单', () => {
    const reasons: string[] = []
    const routes = buildDynamicRoutes({
      menus,
      componentWhitelist: whitelist,
      layoutComponent: AppShell,
      onRejected: (_menu, reason) => reasons.push(reason),
    })

    expect(routes).toHaveLength(1)
    expect(routes[0]?.path).toBe('/alpha')
    const children = routes[0]?.children ?? []
    expect(children.map((child) => child.path)).toEqual(['overview', 'detail'])
    expect(children.map((child) => child.name)).toEqual(['AlphaOverview', 'AlphaDetail'])
    expect(reasons.some((reason) => reason.includes('白名单'))).toBe(true)
    expect(reasons.some((reason) => reason.includes('停用'))).toBe(true)
    expect(reasons.some((reason) => reason.includes('隐藏'))).toBe(true)
    expect(reasons.some((reason) => reason.includes('不合法'))).toBe(true)
  })

  it('权限 store 可注册并重置动态路由', () => {
    setActivePinia(createPinia())
    const permission = usePermissionStore()
    const router = createRouter({
      history: createMemoryHistory(),
      routes: [{ path: '/login', name: 'login', component: Dummy }],
    })

    permission.load({
      menus,
      buttons: [{ permCode: 'alpha:detail:add', operationType: 'ADD' }],
      dataScope: 'PROJECT',
    })
    expect(permission.hasPerm('alpha:overview:view')).toBe(true)
    expect(permission.hasPerm('alpha:detail:add')).toBe(true)
    expect(permission.hasPerm('alpha:unknown')).toBe(false)
    expect(permission.menuTree).toHaveLength(1)

    expect(permission.registerRoutes(router, AppShell, whitelist)).toBe(true)
    expect(router.hasRoute('AlphaOverview')).toBe(true)

    permission.reset(router)
    expect(router.hasRoute('AlphaOverview')).toBe(false)
    expect(permission.routesRegistered).toBe(false)
    expect(resetDynamicRoutes(router)).toBeUndefined()
  })

  it('白名单仅匹配对象自有属性，拒绝 constructor / toString / __proto__', () => {
    const protoMenus: BackendMenu[] = [
      { menuNo: 9, menuTitle: '目录', menuName: 'Proto', menuPath: '/proto', parentNo: 0, sortNo: 10, isShow: 1, menuType: 'DIR' },
      ...(['toString', 'constructor', '__proto__'] as const).map((key, index) => ({
        menuNo: 900 + index,
        menuTitle: key,
        menuName: `Proto${index}`,
        menuPath: `/proto/entry-${index}`,
        parentNo: 9,
        sortNo: 10 + index * 10,
        isShow: 1,
        menuType: 'MENU' as const,
        componentPath: key,
      })),
      { menuNo: 904, menuTitle: '合法项', menuName: 'ProtoOk', menuPath: '/proto/ok', parentNo: 9, sortNo: 40, isShow: 1, menuType: 'MENU', componentPath: 'alpha/overview/index' },
    ]

    const routes = buildDynamicRoutes({
      menus: protoMenus,
      componentWhitelist: whitelist,
      layoutComponent: AppShell,
    })
    expect((routes[0]?.children ?? []).map((child) => child.path)).toEqual(['ok'])
  })

  it('动态路由不得覆盖静态 /login 页面或静态路由名', () => {
    setActivePinia(createPinia())
    const permission = usePermissionStore()
    const router = createRouter({
      history: createMemoryHistory(),
      routes: [{ path: '/login', name: 'login', component: Dummy, meta: { requiresAuth: false } }],
    })

    permission.load({
      menus: [
        { menuNo: 8, menuTitle: '冲突目录', menuName: 'login', menuPath: '/login', parentNo: 0, sortNo: 10, isShow: 1, menuType: 'DIR' },
        { menuNo: 801, menuTitle: '冲突页面', menuName: 'login', menuPath: '/login/entry', parentNo: 8, sortNo: 10, isShow: 1, menuType: 'MENU', componentPath: 'alpha/overview/index' },
        ...menus.filter((menu) => menu.menuNo === 1 || menu.menuNo === 101),
      ],
    })
    permission.registerRoutes(router, AppShell, whitelist)

    expect(router.hasRoute('login')).toBe(true)
    expect(router.resolve('/login').name).toBe('login')
    expect(router.resolve('/login').meta.dynamic).toBeUndefined()
    expect(router.hasRoute('AlphaOverview')).toBe(true)
  })

  it('停用或隐藏菜单及其下级按钮不授予权限码', () => {
    setActivePinia(createPinia())
    const permission = usePermissionStore()
    permission.load({
      menus: [
        { menuNo: 2, menuTitle: '停用目录', menuPath: '/beta', parentNo: 0, sortNo: 10, isShow: 1, status: 'DISABLED', menuType: 'DIR', permCode: 'beta:dir:view' },
        { menuNo: 201, menuTitle: '停用下级', menuPath: '/beta/page', parentNo: 2, sortNo: 10, isShow: 1, menuType: 'MENU', permCode: 'beta:page:view' },
        { menuNo: 101, menuTitle: '概览', menuPath: '/alpha/overview', parentNo: 1, sortNo: 10, isShow: 1, menuType: 'MENU', permCode: 'alpha:overview:view' },
      ],
      buttons: [
        { menuNo: 2, permCode: 'beta:disabled:add' },
        { menuNo: 201, permCode: 'beta:child:add' },
        { menuNo: 101, permCode: 'alpha:detail:add', status: 'DISABLED' },
        { menuNo: 101, permCode: 'alpha:detail:add' },
      ],
    })

    expect(permission.hasPerm('beta:dir:view')).toBe(false)
    expect(permission.hasPerm('beta:page:view')).toBe(false)
    expect(permission.hasPerm('beta:disabled:add')).toBe(false)
    expect(permission.hasPerm('beta:child:add')).toBe(false)
    expect(permission.hasPerm('alpha:detail:add')).toBe(true)
  })
})
