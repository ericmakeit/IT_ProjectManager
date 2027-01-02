import { computed } from 'vue'
import { usePermissionStore } from '@/stores/permission'

/** 按钮与字段权限判断的组合式入口；服务端仍须按权限码独立鉴权 */
export function usePermission() {
  const store = usePermissionStore()

  const hasPerm = (code: string): boolean => store.hasPerm(code)
  const hasAnyPerm = (codes: string[]): boolean => codes.some((code) => store.hasPerm(code))
  const hasAllPerms = (codes: string[]): boolean => codes.every((code) => store.hasPerm(code))
  const permCodes = computed(() => store.permCodes)

  return { hasPerm, hasAnyPerm, hasAllPerms, permCodes }
}
