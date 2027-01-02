<script setup lang="ts">
import { reactive, ref } from 'vue'
import { ElButton, ElInput } from 'element-plus'
import BrandMark from '@/assets/icons/BrandMark.vue'
import EngineeringDraft from '@/assets/icons/EngineeringDraft.vue'
import { validateLoginForm, type FieldErrors, type LoginFormModel } from '@/utils/validate'

const form = reactive<LoginFormModel>({ account: '', password: '' })
const errors = ref<FieldErrors>({})
const showPassword = ref(false)
const notice = ref('')

function clearError(field: keyof FieldErrors): void {
  if (errors.value[field]) {
    errors.value = { ...errors.value, [field]: undefined }
  }
  if (notice.value) notice.value = ''
}

function handleSubmit(): void {
  const nextErrors = validateLoginForm(form)
  errors.value = nextErrors
  notice.value = ''

  if (Object.keys(nextErrors).length > 0) {
    const firstField = nextErrors.account ? 'login-account' : 'login-password'
    document.getElementById(firstField)?.focus()
    return
  }

  // 阶段 0 不发起认证请求、不签发令牌、不保存凭据；认证由阶段 1 实现
  form.password = ''
  showPassword.value = false
  notice.value = '身份认证尚未开放。当前为阶段 0 环境骨架，本次输入未发送、未保存。'
}
</script>

<template>
  <div class="login-page">
    <EngineeringDraft />
    <section class="login-panel" aria-labelledby="login-title">
      <header class="login-panel__header">
        <BrandMark />
        <div class="login-panel__identity">
          <h1 id="login-title" class="type-h1">IT 项目管理系统</h1>
          <p class="type-sub login-panel__scope">项目 · 设计 · 成本 · 报价</p>
        </div>
      </header>

      <hr class="hairline login-panel__rule" />

      <div class="login-panel__intro">
        <h2 class="type-h3">账号登录</h2>
        <p id="login-intro" class="type-sub">请输入账号与密码</p>
      </div>

      <form class="login-form" novalidate aria-describedby="login-intro" @submit.prevent="handleSubmit">
        <div class="login-field">
          <label class="login-field__label" for="login-account">账号</label>
          <ElInput
            id="login-account"
            v-model="form.account"
            name="account"
            type="text"
            autocomplete="username"
            maxlength="64"
            placeholder="请输入账号"
            :aria-invalid="Boolean(errors.account)"
            :aria-describedby="errors.account ? 'login-account-error' : undefined"
            :class="{ 'login-input--invalid': Boolean(errors.account) }"
            @input="clearError('account')"
          />
          <p
            v-if="errors.account"
            id="login-account-error"
            class="login-field__error"
            role="alert"
          >
            <svg viewBox="0 0 16 16" fill="none" aria-hidden="true" focusable="false">
              <circle cx="8" cy="8" r="6.25" stroke="currentColor" stroke-width="1.4" />
              <path d="M8 4.75V8.75M8 11.25H8.01" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" />
            </svg>
            <span>{{ errors.account }}</span>
          </p>
        </div>

        <div class="login-field">
          <label class="login-field__label" for="login-password">密码</label>
          <ElInput
            id="login-password"
            v-model="form.password"
            name="password"
            :type="showPassword ? 'text' : 'password'"
            autocomplete="current-password"
            maxlength="128"
            placeholder="请输入密码"
            :aria-invalid="Boolean(errors.password)"
            :aria-describedby="errors.password ? 'login-password-error' : undefined"
            :class="{ 'login-input--invalid': Boolean(errors.password) }"
            @input="clearError('password')"
          >
            <template #suffix>
              <button
                type="button"
                class="password-toggle"
                :aria-label="showPassword ? '隐藏密码' : '显示密码'"
                :aria-pressed="showPassword"
                @click="showPassword = !showPassword"
              >
                <svg v-if="showPassword" viewBox="0 0 20 20" fill="none" aria-hidden="true" focusable="false">
                  <path d="M2.5 10S5.5 5.25 10 5.25 17.5 10 17.5 10 14.5 14.75 10 14.75 2.5 10 2.5 10Z" stroke="currentColor" stroke-width="1.4" stroke-linejoin="round" />
                  <circle cx="10" cy="10" r="2.25" stroke="currentColor" stroke-width="1.4" />
                  <path d="M3.5 16.5 16.5 3.5" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" />
                </svg>
                <svg v-else viewBox="0 0 20 20" fill="none" aria-hidden="true" focusable="false">
                  <path d="M2.5 10S5.5 5.25 10 5.25 17.5 10 17.5 10 14.5 14.75 10 14.75 2.5 10 2.5 10Z" stroke="currentColor" stroke-width="1.4" stroke-linejoin="round" />
                  <circle cx="10" cy="10" r="2.25" stroke="currentColor" stroke-width="1.4" />
                </svg>
              </button>
            </template>
          </ElInput>
          <p
            v-if="errors.password"
            id="login-password-error"
            class="login-field__error"
            role="alert"
          >
            <svg viewBox="0 0 16 16" fill="none" aria-hidden="true" focusable="false">
              <circle cx="8" cy="8" r="6.25" stroke="currentColor" stroke-width="1.4" />
              <path d="M8 4.75V8.75M8 11.25H8.01" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" />
            </svg>
            <span>{{ errors.password }}</span>
          </p>
        </div>

        <ElButton class="login-form__submit" type="primary" native-type="submit">
          登录
        </ElButton>

        <div v-if="notice" class="login-notice" role="status" aria-live="polite">
          <svg viewBox="0 0 16 16" fill="none" aria-hidden="true" focusable="false">
            <circle cx="8" cy="8" r="6.25" stroke="currentColor" stroke-width="1.4" />
            <path d="M8 7.25V11M8 4.75H8.01" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" />
          </svg>
          <span>{{ notice }}</span>
        </div>
      </form>

      <hr class="hairline login-panel__rule" />

      <footer class="login-panel__footer">
        <p class="type-min">认证功能将在阶段 1 接入</p>
      </footer>
    </section>
  </div>
</template>

<style scoped>
.login-page {
  position: relative;
  display: grid;
  place-items: center;
  min-height: 100vh;
  min-height: 100dvh;
  padding: clamp(16px, 4vw, 48px);
  background: var(--bg-grouped);
  overflow: hidden;
}

.login-panel {
  position: relative;
  width: min(424px, 100%);
  padding: 32px 32px 24px;
  border-radius: var(--radius-lg);
  background: var(--bg-cell);
  box-shadow: var(--shadow-panel);
}

.login-panel__header {
  display: flex;
  align-items: center;
  gap: var(--space-4);
}

.login-panel__identity {
  display: flex;
  flex-direction: column;
  gap: var(--space-1);
  min-width: 0;
}

.login-panel__scope {
  letter-spacing: 0.02em;
}

.login-panel__rule {
  margin: var(--space-6) 0;
}

.login-panel__intro {
  display: flex;
  flex-direction: column;
  gap: var(--space-1);
  margin-bottom: var(--space-5);
}

.login-form {
  display: flex;
  flex-direction: column;
  gap: var(--space-4);
}

.login-field {
  display: flex;
  flex-direction: column;
  gap: var(--space-2);
}

.login-field__label {
  font-size: 13px;
  line-height: 20px;
  font-weight: 500;
  color: var(--label);
}

.login-field :deep(.el-input__wrapper) {
  padding-left: 12px;
  padding-right: 8px;
  background: var(--el-fill-color-blank);
  box-shadow: 0 0 0 0.5px var(--el-border-color) inset;
  transition: box-shadow var(--dur-fast) var(--ease-sheet);
}

.login-field :deep(.el-input__wrapper:focus-within) {
  box-shadow: 0 0 0 0.5px var(--accent-fill) inset;
}

.login-field :deep(.el-input__wrapper:has(input:focus-visible)) {
  outline: 3px solid var(--accent);
  outline-offset: 2px;
}

.login-field :deep(input) {
  font-size: 13px;
  color: var(--label);
}

.login-field :deep(input::placeholder) {
  color: var(--placeholder);
}

.login-input--invalid :deep(.el-input__wrapper) {
  box-shadow: 0 0 0 0.5px var(--danger-fill) inset;
}

.password-toggle {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 28px;
  height: 28px;
  padding: 0;
  border: 0;
  border-radius: var(--radius-sm);
  background: transparent;
  color: var(--label-2);
  cursor: pointer;
  transition: color var(--dur-fast) var(--ease-sheet),
              background-color var(--dur-fast) var(--ease-sheet);
}

.password-toggle:hover {
  color: var(--label);
  background: var(--bg-hover);
}

.password-toggle svg {
  width: 16px;
  height: 16px;
}

.login-field__error,
.login-notice {
  display: flex;
  align-items: flex-start;
  gap: var(--space-2);
  font-size: 12px;
  line-height: 18px;
}

.login-field__error {
  color: var(--danger-text);
}

.login-notice {
  padding: var(--space-3);
  border-radius: var(--radius-md);
  background: var(--info-bg);
  color: var(--info-text);
}

.login-field__error svg,
.login-notice svg {
  width: 14px;
  height: 14px;
  margin-top: 2px;
  flex: none;
}

.login-form__submit {
  width: 100%;
  margin-top: var(--space-2);
  font-weight: 500;
}

.login-panel__footer {
  display: flex;
  justify-content: center;
}

@media (max-width: 900px) {
  .login-panel {
    padding: 28px 24px 20px;
  }
}

@media (max-width: 480px) {
  .login-page {
    padding: 16px;
    align-items: start;
  }
  .login-panel {
    margin-top: clamp(12px, 8vh, 64px);
    padding: 24px 20px 20px;
  }
  .login-panel__header {
    gap: var(--space-3);
  }
  .login-panel__rule {
    margin: var(--space-5) 0;
  }
}
</style>
