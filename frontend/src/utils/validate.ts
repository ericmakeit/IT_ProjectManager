/** 阶段 0 仅做本地表单格式校验；身份校验属于阶段 1，由后端负责 */

const ACCOUNT_PATTERN = /^[A-Za-z0-9._@-]{2,64}$/
const PASSWORD_MAX_LENGTH = 128

export interface LoginFormModel {
  account: string
  password: string
}

export interface FieldErrors {
  account?: string
  password?: string
}

export function validateLoginForm(form: LoginFormModel): FieldErrors {
  const errors: FieldErrors = {}
  const account = form.account.trim()

  if (!account) {
    errors.account = '请输入账号'
  } else if (!ACCOUNT_PATTERN.test(account)) {
    errors.account = '账号需为 2–64 位字母、数字或 . _ @ - 字符'
  }

  if (!form.password) {
    errors.password = '请输入密码'
  } else if (form.password.length > PASSWORD_MAX_LENGTH) {
    errors.password = `密码长度不能超过 ${PASSWORD_MAX_LENGTH} 个字符`
  }

  return errors
}
