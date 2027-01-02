import { defineStore } from 'pinia'
import { computed, ref } from 'vue'

export interface UserProfile {
  id: number
  username: string
  displayName?: string
  companyId?: number
  dataScope?: 'ALL' | 'PROJECT' | 'SELF'
}

/** 令牌仅保存在内存中；阶段 0 不执行登录、不落盘凭据 */
export const useUserStore = defineStore('user', () => {
  const token = ref<string | null>(null)
  const profile = ref<UserProfile | null>(null)

  const isAuthenticated = computed(() => Boolean(token.value))

  function setSession(nextToken: string, nextProfile: UserProfile | null = null): void {
    token.value = nextToken
    profile.value = nextProfile
  }

  function clearSession(): void {
    token.value = null
    profile.value = null
  }

  return { token, profile, isAuthenticated, setSession, clearSession }
})
