/** 统一返回结构：开发说明文档 §八（二） */
export interface ApiEnvelope<T> {
  code: number
  message: string
  data: T
  traceId: string
}

export const API_SUCCESS_CODE = 0
export const API_BUSINESS_PREFIX = '/api/v1'
export const HEALTH_PATH = '/actuator/health'

export interface HealthData {
  status: string
}

export interface PageResult<T> {
  list: T[]
  total: number
  pageNum: number
  pageSize: number
}

export class ApiError extends Error {
  readonly code: number
  readonly traceId?: string

  constructor(code: number, message: string, traceId?: string) {
    super(message)
    this.name = 'ApiError'
    this.code = code
    this.traceId = traceId
  }
}

export function isApiEnvelope(value: unknown): value is ApiEnvelope<unknown> {
  if (typeof value !== 'object' || value === null) return false
  const candidate = value as Record<string, unknown>
  return (
    typeof candidate.code === 'number' &&
    typeof candidate.message === 'string' &&
    'data' in candidate &&
    typeof candidate.traceId === 'string'
  )
}
