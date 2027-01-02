import { defineStore } from 'pinia'
import { ref } from 'vue'

export interface DictItem {
  label: string
  value: string | number
}

/** 字典缓存：数据由后端字典接口下发，阶段 0 不预置任何业务字典 */
export const useDictStore = defineStore('dict', () => {
  const cache = ref<Record<string, DictItem[]>>({})

  function set(dictType: string, items: DictItem[]): void {
    cache.value[dictType] = items
  }

  function get(dictType: string): DictItem[] {
    return cache.value[dictType] ?? []
  }

  function clear(): void {
    cache.value = {}
  }

  return { cache, set, get, clear }
})
