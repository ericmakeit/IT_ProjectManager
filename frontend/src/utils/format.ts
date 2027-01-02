/** 金额与数量格式：UI 提示词文档 §八（十），统一右对齐 + 千分位 + tabular-nums */
const numberFormatterCache = new Map<number, Intl.NumberFormat>()

function formatter(fractionDigits: number): Intl.NumberFormat {
  let cached = numberFormatterCache.get(fractionDigits)
  if (!cached) {
    cached = new Intl.NumberFormat('zh-CN', {
      minimumFractionDigits: fractionDigits,
      maximumFractionDigits: fractionDigits,
    })
    numberFormatterCache.set(fractionDigits, cached)
  }
  return cached
}

function formatNumber(value: number | string, fractionDigits: number): string {
  const numeric = typeof value === 'number' ? value : Number(value)
  if (!Number.isFinite(numeric)) return '—'
  return formatter(fractionDigits).format(numeric)
}

export const formatMoney = (value: number | string): string => formatNumber(value, 2)
export const formatQty = (value: number | string): string => formatNumber(value, 4)
export const formatFactor = (value: number | string): string => formatNumber(value, 6)
export const formatUnitPrice = (value: number | string): string => formatNumber(value, 4)
export const formatPercent = (value: number | string): string =>
  `${formatNumber(typeof value === 'number' ? value * 100 : Number(value) * 100, 2)}%`
