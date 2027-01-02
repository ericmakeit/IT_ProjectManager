import { describe, expect, it } from 'vitest'
import { validateLoginForm } from '@/utils/validate'

describe('本地登录表单校验', () => {
  it('空表单要求填写账号与密码', () => {
    const errors = validateLoginForm({ account: '', password: '' })
    expect(errors.account).toBe('请输入账号')
    expect(errors.password).toBe('请输入密码')
  })

  it('拒绝非法账号字符与超长密码', () => {
    const errors = validateLoginForm({ account: 'a', password: 'x'.repeat(129) })
    expect(errors.account).toContain('2–64')
    expect(errors.password).toContain('128')
  })

  it('合法账号密码无错误', () => {
    expect(validateLoginForm({ account: 'operator.01', password: 'any-secret' })).toEqual({})
  })
})
