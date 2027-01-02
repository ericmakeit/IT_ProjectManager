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

  it('切换权限码后只响应新权限', async () => {
    const pinia = createPinia()
    setActivePinia(pinia)
    const permission = usePermissionStore()
    const wrapper = mount(Host, {
      props: { code: 'alpha:detail:add' },
      global: { plugins: [pinia] },
    })

    permission.load({ menus: [], permCodes: ['alpha:detail:add'] })
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(true)

    await wrapper.setProps({ code: 'beta:detail:add' })
    expect(wrapper.find('button').exists()).toBe(false)

    permission.reset()
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(false)

    permission.load({ menus: [], permCodes: ['alpha:detail:add'] })
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(false)

    permission.load({ menus: [], permCodes: ['beta:detail:add'] })
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(true)

    wrapper.unmount()
  })

  it('权限码从空值变为有效值后，仍响应授权和撤销', async () => {
    const pinia = createPinia()
    setActivePinia(pinia)
    const permission = usePermissionStore()
    const wrapper = mount(Host, { props: { code: '' }, global: { plugins: [pinia] } })
    expect(wrapper.find('button').exists()).toBe(false)
    await wrapper.setProps({ code: 'beta:view' })
    permission.load({ menus: [], permCodes: ['beta:view'] })
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(true)
    permission.reset()
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(false)
    wrapper.unmount()
  })

  it('运行期切换 any 修饰符后按新条件检查', async () => {
    const pinia = createPinia()
    setActivePinia(pinia)
    const permission = usePermissionStore()
    const wrapper = mount(Host, {
      props: { code: ['alpha:view', 'alpha:edit'], any: false },
      global: { plugins: [pinia] },
    })

    permission.load({ menus: [], permCodes: ['alpha:view'] })
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(false)

    await wrapper.setProps({ any: true })
    expect(wrapper.find('button').exists()).toBe(true)

    permission.reset()
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(false)

    permission.load({ menus: [], permCodes: ['alpha:view'] })
    await nextTick()
    expect(wrapper.find('button').exists()).toBe(true)

    wrapper.unmount()
  })
})
