import { AxiosError, type AxiosAdapter } from 'axios'
import { createPinia, setActivePinia } from 'pinia'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { businessClient, healthClient, parseFilename, request, setUnauthorizedHandler } from '@/api/client'
import { checkHealth } from '@/api/health'
import { useUserStore } from '@/stores/user'
import { ApiError, HEALTH_PATH } from '@/types/api'

vi.mock('element-plus', () => ({ ElMessage: { error: vi.fn() } }))

const adapter = (data: unknown, status = 200): AxiosAdapter =>
  async (config) => {
    const response = {
      data,
      status,
      statusText: status >= 400 ? 'Error' : 'OK',
      headers: {},
      config,
    }
    if (status >= 400) {
      throw new AxiosError('Request failed', 'ERR_BAD_RESPONSE', config, null, response)
    }
    return response
  }

afterEach(() => {
  setUnauthorizedHandler(null)
  businessClient.defaults.adapter = undefined
  healthClient.defaults.adapter = undefined
})

describe('请求封装', () => {
  it('按 {code,message,data,traceId} 解包并注入令牌', async () => {
    const pinia = createPinia()
    setActivePinia(pinia)
    useUserStore().setSession('memory-token')
    let seenAuth = ''
    businessClient.defaults.adapter = async (config) => {
      seenAuth = String(config.headers?.Authorization ?? '')
      return {
        data: { code: 0, message: 'OK', data: { ok: true }, traceId: 'trace-1' },
        status: 200,
        statusText: 'OK',
        headers: {},
        config,
      }
    }

    const result = await request<{ ok: boolean }>({ url: '/samples' })
    expect(result).toEqual({ ok: true })
    expect(seenAuth).toBe('Bearer memory-token')
  })

  it('业务错误码抛出 ApiError 并保留 traceId', async () => {
    businessClient.defaults.adapter = adapter({
      code: 40001,
      message: '参数错误',
      data: null,
      traceId: 'trace-err',
    })
    await expect(request({ url: '/samples' })).rejects.toMatchObject({
      name: 'ApiError',
      code: 40001,
      message: '参数错误',
      traceId: 'trace-err',
    } satisfies Partial<ApiError>)
  })

  it('401 清理内存会话并触发未授权回调', async () => {
    const pinia = createPinia()
    setActivePinia(pinia)
    const user = useUserStore()
    user.setSession('memory-token')
    const onUnauthorized = vi.fn()
    setUnauthorizedHandler(onUnauthorized)
    businessClient.defaults.adapter = adapter({ message: 'Unauthorized' }, 401)

    await expect(request({ url: '/samples' })).rejects.toBeInstanceOf(ApiError)
    expect(user.token).toBeNull()
    expect(onUnauthorized).toHaveBeenCalledOnce()
  })

  it('解析下载文件名并仅调用 GET /actuator/health', async () => {
    expect(parseFilename("attachment; filename*=UTF-8''%E6%8A%A5%E4%BB%B7%E5%8D%95.xlsx")).toBe('报价单.xlsx')
    expect(parseFilename('attachment; filename="quote.xlsx"')).toBe('quote.xlsx')

    let requestedUrl = ''
    healthClient.defaults.adapter = async (config) => {
      requestedUrl = `${config.baseURL ?? ''}${config.url ?? ''}`
      return {
        data: { status: 'UP' },
        status: 200,
        statusText: 'OK',
        headers: {},
        config,
      }
    }
    await expect(checkHealth()).resolves.toEqual({ status: 'UP' })
    expect(requestedUrl).toBe(HEALTH_PATH)
  })
})
