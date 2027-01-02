import { ElMessage } from 'element-plus'
import { createRouter, createWebHistory, type RouteRecordRaw } from 'vue-router'
import { useUserStore } from '@/stores/user'

/** 仅含静态框架路由；业务路由全部由后端菜单 + 合法组件白名单动态注册 */
const staticRoutes: RouteRecordRaw[] = [
  { path: '/', name: 'root', redirect: '/login' },
  {
    path: '/login',
    name: 'login',
    component: () => import('@/views/login/index.vue'),
    meta: { requiresAuth: false, title: '登录' },
  },
  ...(import.meta.env.DEV
    ? [
        {
          path: '/style-guide',
          name: 'style-guide',
          component: () => import('@/views/style-guide/index.vue'),
          meta: { requiresAuth: false, title: '样式指南' },
        },
      ]
    : []),
  {
    path: '/:pathMatch(.*)*',
    name: 'not-found',
    redirect: '/login',
  },
]

export const router = createRouter({
  history: createWebHistory(),
  routes: staticRoutes,
  scrollBehavior: () => ({ top: 0 }),
})

let noticeShown = false

router.beforeEach((to) => {
  const userStore = useUserStore()

  if (to.name === 'login' || to.name === 'style-guide' || to.name === 'root') {
    return true
  }

  if (to.meta.requiresAuth && !userStore.isAuthenticated) {
    return {
      name: 'login',
      query: to.path === '/' ? undefined : { redirect: to.fullPath },
    }
  }

  const hasDynamicMatch = to.matched.some((record) => record.meta.dynamic)
  if (!hasDynamicMatch) {
    if (!noticeShown) {
      ElMessage.warning('页面尚未开放或暂无访问权限')
      noticeShown = true
    }
    return { name: 'login' }
  }

  return true
})
