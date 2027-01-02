import axios, { type AxiosError, type AxiosRequestConfig, type AxiosResponse } from 'axios'
import { ElMessage } from 'element-plus'
import { getActivePinia } from 'pinia'
import {
  API_BUSINESS_PREFIX,
  API_SUCCESS_CODE,
  ApiError,
  isApiEnvelope,
} from '@/types/api'
import { useUserStore } from '@/stores/user'

export interface RequestConfig extends AxiosRequestConfig {
  /** 静默模式：不弹出全局错误提示（如后台健康探测） */
  silent?: boolean
}

export interface DownloadResult {
  blob: Blob
  filename: string
}

let unauthorizedHandler: (() => void) | null = null

/** 由应用入口注入 401 跳转行为，避免请求层与路由层循环依赖 */
export function setUnauthorizedHandler(handler: (() => void) | null): void {
  unauthorizedHandler = handler
}

function currentToken(): string | null {
  if (!getActivePinia()) return null
  return useUserStore().token
}

function handleSessionExpired(): void {
  if (getActivePinia()) {
    useUserStore().clearSession()
  }
  unauthorizedHandler?.()
}

function httpStatusMessage(status: number): string {
  switch (status) {
    case 400: return '请求参数有误，请检查填写内容后重试'
    case 401: return '登录状态已失效，请重新登录'
    case 403: return '当前账号无此操作权限，请联系管理员'
    case 404: return '请求的资源不存在'
    case 409: return '当前状态不允许此操作，请刷新后重试'
    default: return `请求失败（HTTP ${status}），请稍后重试`
  }
}

function createClient(baseURL: string, defaultTimeout: number) {
  const instance = axios.create({ baseURL, timeout: defaultTimeout })

  instance.interceptors.request.use((config) => {
    const token = currentToken()
    if (token) {
      config.headers.Authorization = `Bearer ${token}`
    }
    return config
  })

  instance.interceptors.response.use(
    (response) => {
      const payload: unknown = response.data
      if (isApiEnvelope(payload) && payload.code !== API_SUCCESS_CODE) {
        return Promise.reject(
          new ApiError(
            payload.code,
            payload.message || '请求未成功，请稍后重试',
            payload.traceId,
          ),
        )
      }
      return response
    },
    (error: AxiosError) => {
      const status = error.response?.status
      const config = error.config as RequestConfig | undefined
      const message = httpStatusMessage(status ?? 0)

      if (status === 401) {
        handleSessionExpired()
      }
      if (!config?.silent) {
        ElMessage.error(message)
      }
      return Promise.reject(new ApiError(status ?? -1, message))
    },
  )

  return instance
}

/** 业务接口实例：统一前缀 /api/v1 */
export const businessClient = createClient(API_BUSINESS_PREFIX, 15000)

/** 运维健康探测实例：/actuator/health 不在业务前缀下 */
export const healthClient = createClient('', 5000)

export async function request<T>(config: RequestConfig): Promise<T> {
  const response: AxiosResponse<unknown> = await businessClient.request(config)
  const payload: unknown = response.data
  return (isApiEnvelope(payload) ? payload.data : payload) as T
}

export async function requestBlob(config: RequestConfig): Promise<DownloadResult> {
  const response: AxiosResponse<Blob> = await businessClient.request({
    ...config,
    responseType: 'blob',
  })
  return {
    blob: response.data,
    filename: parseFilename(response.headers?.['content-disposition']),
  }
}

export function parseFilename(contentDisposition?: string): string {
  if (!contentDisposition) return 'download'
  const encoded = /filename\*=UTF-8''([^;]+)/i.exec(contentDisposition)
  if (encoded?.[1]) {
    try {
      return decodeURIComponent(encoded[1])
    } catch {
      // 回退到普通 filename
    }
  }
  const plain = /filename="([^"]+)"/i.exec(contentDisposition)
  return plain?.[1] ?? 'download'
}
