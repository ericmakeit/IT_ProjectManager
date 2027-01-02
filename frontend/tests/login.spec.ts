import { createPinia } from 'pinia'
import { nextTick } from 'vue'
import { mount } from '@vue/test-utils'
import { describe, expect, it, vi } from 'vitest'
import LoginView from '@/views/login/index.vue'

async function mountLogin() {
  const wrapper = mount(LoginView, { global: { plugins: [createPinia()] } })
  // Element Plus 在 onMounted 内为内部 input 绑定 id，下一 tick 后可通过选择器定位
  await nextTick()
  return wrapper
}

async function submitForm(wrapper: Awaited<ReturnType<typeof mountLogin>>) {
  await wrapper.find('form').trigger('submit')
}

describe('阶段 0 登录页', () => {
  it('标签与输入框正确关联且密码控件有无障碍名称', async () => {
    const wrapper = await mountLogin()

    expect(wrapper.find('label[for="login-account"]').exists()).toBe(true)
    expect(wrapper.find('#login-account').element.tagName).toBe('INPUT')
    expect(wrapper.find('label[for="login-password"]').exists()).toBe(true)
    expect(wrapper.find('#login-password').element.tagName).toBe('INPUT')
    expect(wrapper.find('.password-toggle').attributes('aria-label')).toBe('显示密码')
  })

  it('空表单与非法账号显示本地校验错误', async () => {
    const wrapper = await mountLogin()
    await submitForm(wrapper)

    expect(wrapper.find('#login-account-error').text()).toBe('请输入账号')
    expect(wrapper.find('#login-password-error').text()).toBe('请输入密码')
    expect(wrapper.find('.login-notice').exists()).toBe(false)

    await wrapper.find('#login-account').setValue('a')
    await wrapper.find('#login-password').setValue('local-only-secret')
    await submitForm(wrapper)
    expect(wrapper.find('#login-account-error').text()).toContain('2–64')
    expect(wrapper.find('.login-notice').exists()).toBe(false)
  })

  it('合法表单仅温和提示认证未开放，不发送密码、不保存凭据', async () => {
    const storageSpy = vi.spyOn(Storage.prototype, 'setItem')
    const fetchSpy = vi.spyOn(globalThis, 'fetch')
    const wrapper = await mountLogin()

    await wrapper.find('#login-account').setValue('operator.01')
    await wrapper.find('#login-password').setValue('local-only-secret')
    await submitForm(wrapper)

    const notice = wrapper.find('.login-notice')
    expect(notice.exists()).toBe(true)
    expect(notice.text()).toContain('身份认证尚未开放')
    expect(notice.text()).toContain('未发送、未保存')
    expect((wrapper.find('#login-password').element as HTMLInputElement).value).toBe('')
    expect(storageSpy).not.toHaveBeenCalled()
    expect(fetchSpy).not.toHaveBeenCalled()
  })
})
