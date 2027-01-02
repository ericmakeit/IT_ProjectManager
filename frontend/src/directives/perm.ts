import { shallowReactive, watchEffect, type Directive, type WatchHandle } from 'vue'
import { getActivePinia } from 'pinia'
import { usePermissionStore } from '@/stores/permission'

type PermValue = string | string[]

interface PermState {
  parent: Node
  anchor: Comment
  removed: boolean
  stopWatch: WatchHandle | null
  requirement: { codes: PermValue; any: boolean }
}

const states = new WeakMap<HTMLElement, PermState>()

function hasPermission(value: PermValue, any: boolean): boolean {
  const required = Array.isArray(value) ? value.filter(Boolean) : value ? [value] : []
  if (required.length === 0) return false
  if (!getActivePinia()) return false
  const store = usePermissionStore()
  return any
    ? required.some((code) => store.hasPerm(code))
    : required.every((code) => store.hasPerm(code))
}

function syncVisibility(el: HTMLElement, state: PermState): void {
  const allowed = hasPermission(state.requirement.codes, state.requirement.any)
  if (allowed && state.removed) {
    state.parent.insertBefore(el, state.anchor)
    state.removed = false
  } else if (!allowed && !state.removed) {
    state.parent.removeChild(el)
    state.removed = true
  }
}

/**
 * 按钮级显隐控制；后端接口须按同一权限码独立鉴权（开发说明 §7.3）。
 * 监听 Pinia 权限变化以实时响应授权与撤销，unmounted 时清理监听与占位注释。
 */
export const permDirective: Directive<HTMLElement, PermValue> = {
  mounted(el, binding) {
    const parent = el.parentNode
    if (!parent) return
    const anchor = document.createComment('v-perm')
    parent.insertBefore(anchor, el)
    const state: PermState = {
      parent,
      anchor,
      removed: false,
      stopWatch: null,
      requirement: shallowReactive({ codes: binding.value, any: Boolean(binding.modifiers.any) }),
    }
    states.set(el, state)
    syncVisibility(el, state)

    // 权限码可因登录、刷新或登出独立变化，不能依赖宿主组件重渲染
    if (getActivePinia()) {
      state.stopWatch = watchEffect(() => syncVisibility(el, state), { flush: 'post' })
    }
  },
  updated(el, binding) {
    const state = states.get(el)
    if (!state) return
    state.requirement.codes = binding.value
    state.requirement.any = Boolean(binding.modifiers.any)
    syncVisibility(el, state)
  },
  unmounted(el) {
    const state = states.get(el)
    if (!state) return
    state.stopWatch?.()
    state.anchor.parentNode?.removeChild(state.anchor)
    states.delete(el)
  },
}
