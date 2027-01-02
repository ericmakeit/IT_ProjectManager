import { createPinia, setActivePinia } from 'pinia'
import { defineComponent, h, nextTick, withDirectives } from 'vue'
import { mount } from '@vue/test-utils'
import { describe, expect, it } from 'vitest'
import { permDirective } from '@/directives/perm'
import { usePermissionStore } from '@/stores/permission'

const Host = defineComponent({
  props: { code: { type: [String, Array], required: true }, any: { type: Boolean, default: false } },
  setup(props) {
    return () =>
      h('div', [
        withDirectives(h('button', '受限操作'), [
          [permDirective, props.code as string | string[], undefined, { any: props.any }],
        ]),
      ])
  },
})

describe('v-perm 权限指令', () => {
  it('随权限授予、撤销与再授予实时显隐', async () => {
    const pinia = createPinia()
    setActivePinia(pinia)
    const permission = usePermissionStore()
    const wrapper = mount(Host, {
      props: { code: 'alpha:detail:add' },
      global: { plugins: [pinia] },
    })

    expect(wrapper.find('button').exists()).toBe(false)

    permission.load({ menus: [], permCodes: ['alpha:detail:add'] })
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(true)
    expect(wrapper.find('button').text()).toBe('受限操作')

    permission.reset()
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(false)

    permission.load({ menus: [], permCodes: ['alpha:detail:add'] })
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(true)

    wrapper.unmount()
  })

  it('支持 any 修饰符并在卸载时清理占位注释与监听', async () => {
    const pinia = createPinia()
    setActivePinia(pinia)
    const permission = usePermissionStore()
    const wrapper = mount(Host, {
      props: { code: ['alpha:view', 'alpha:edit'], any: true },
      global: { plugins: [pinia] },
      attachTo: document.body,
    })

    permission.load({ menus: [], permCodes: ['alpha:edit'] })
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(true)

    permission.reset()
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(false)

    const host = wrapper.element.parentElement
    wrapper.unmount()
    expect(host?.innerHTML).not.toContain('v-perm')
  })
})
