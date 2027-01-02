import type { AxiosResponse } from 'axios'
import { healthClient, type RequestConfig } from '@/api/client'
import { API_SUCCESS_CODE, HEALTH_PATH, isApiEnvelope } from '@/types/api'

/** 阶段 0 唯一可用的外部接口：GET /actuator/health */
export async function checkHealth(): Promise<{ status: string }> {
  const response: AxiosResponse<unknown> = await healthClient.get(HEALTH_PATH, {
    silent: true,
  } as RequestConfig)
  const payload: unknown = response.data
  if (isApiEnvelope(payload)) {
    const data = payload.data
    if (typeof data === 'object' && data !== null && 'status' in data) {
      return { status: String((data as { status: unknown }).status) }
    }
    return { status: payload.code === API_SUCCESS_CODE ? 'UP' : 'DOWN' }
  }
  if (typeof payload === 'object' && payload !== null && 'status' in payload) {
    return { status: String((payload as { status: unknown }).status) }
  }
  return { status: 'UNKNOWN' }
}
