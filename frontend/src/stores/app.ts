import { defineStore } from 'pinia'
import { ref } from 'vue'

/** 主题跟随操作系统偏好，不提供应用内明暗开关 */
export const useAppStore = defineStore('app', () => {
  const isDark = ref(false)
  let media: MediaQueryList | null = null
  let listener: ((event: MediaQueryListEvent) => void) | null = null

  function syncDark(matches: boolean): void {
    isDark.value = matches
    if (typeof document !== 'undefined') {
      document.documentElement.classList.toggle('dark', matches)
    }
  }

  function initTheme(): void {
    if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') return
    media = window.matchMedia('(prefers-color-scheme: dark)')
    syncDark(media.matches)
    listener = (event: MediaQueryListEvent) => syncDark(event.matches)
    media.addEventListener('change', listener)
  }

  function disposeTheme(): void {
    if (media && listener) {
      media.removeEventListener('change', listener)
    }
    media = null
    listener = null
  }

  return { isDark, initTheme, disposeTheme }
})
