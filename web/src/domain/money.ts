import type { TransactionKind } from './types'
import { signOf } from './types'

// Money is an integer count of minor units (cents), as on the phone. The app
// stores every currency with two decimal places (Money.scale), so the same
// divisor is used here regardless of currency.

export const SCALE = 2
const DIVISOR = 10 ** SCALE

export const sum = (values: readonly number[]): number => values.reduce((total, v) => total + v, 0)

/** `value / total`, or 0 when the total is zero. */
export const fraction = (value: number, total: number): number => (total === 0 ? 0 : value / total)

export type SignStyle = 'none' | 'minusOnly' | 'alwaysShowPlus'

const formatters = new Map<string, Intl.NumberFormat>()

function formatter(currencyCode: string, locale?: string): Intl.NumberFormat {
  const key = `${locale ?? ''}|${currencyCode}`
  let f = formatters.get(key)
  if (!f) {
    f = new Intl.NumberFormat(locale, { style: 'currency', currency: currencyCode })
    formatters.set(key, f)
  }
  return f
}

/** Formats a signed amount, e.g. a balance. */
export function formatSigned(minorUnits: number, currencyCode: string, locale?: string): string {
  return formatter(currencyCode, locale).format(minorUnits / DIVISOR)
}

/** Formats a non-negative amount with the sign its kind implies. Zero is never signed. */
export function formatAmount(
  minorUnits: number,
  kind: TransactionKind,
  currencyCode: string,
  style: SignStyle = 'minusOnly',
  locale?: string,
): string {
  const magnitude = Math.abs(minorUnits)
  if (style === 'none' || magnitude === 0) return formatSigned(magnitude, currencyCode, locale)
  const signed = signOf(kind) < 0 ? -magnitude : magnitude
  const text = formatSigned(signed, currencyCode, locale)
  return style === 'alwaysShowPlus' && signed > 0 ? `+${text}` : text
}

/**
 * Parses what someone typed ("12", "12.5", "1,234.56", "$12") into minor
 * units, or null if it is not an amount. Negative input is refused; the
 * direction of an entry comes from its kind.
 */
export function parseAmount(text: string): number | null {
  const cleaned = text.replace(/[\s,$€£¥]/g, '')
  if (!/^\d+(\.\d{0,2})?$/.test(cleaned) && !/^\.\d{1,2}$/.test(cleaned)) return null
  const [whole, part = ''] = cleaned.split('.')
  const minor = Number(whole || '0') * DIVISOR + Number(part.padEnd(SCALE, '0'))
  return Number.isSafeInteger(minor) ? minor : null
}

/** Like parseAmount, but a leading minus (an overspent envelope) is allowed. */
export function parseSignedAmount(text: string): number | null {
  const trimmed = text.trim()
  const negative = trimmed.startsWith('-') || trimmed.startsWith('\u2212')
  const value = parseAmount(negative ? trimmed.slice(1) : trimmed)
  return value === null ? null : negative ? -value : value
}

/** Minor units as an editable string, e.g. 1250 → "12.50". */
export const toInput = (minorUnits: number): string => (minorUnits / DIVISOR).toFixed(SCALE)
