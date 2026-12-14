// How to read one bank's file: which column holds what. Built-in banks
// (presets.ts) and layouts the household saved (`import_profiles.mapping`)
// share this shape, so it is also what gets stored as JSON. The iPhone app's
// `ImportMapping` decodes the same JSON.

export type DateFormat =
  | 'yyyy-MM-dd' // 2026-12-04
  | 'M/d/yyyy' // 12/4/2026 or 12/04/2026
  | 'd/M/yyyy' // 4/12/2026
  | 'dd-MMM-yy' // 04-Dec-26, or 04-Dec-2026
  | 'MMM d, yyyy' // Dec 4, 2026

export const DATE_FORMATS: readonly DateFormat[] = ['yyyy-MM-dd', 'M/d/yyyy', 'd/M/yyyy', 'dd-MMM-yy', 'MMM d, yyyy']

/**
 * One amount column, or separate money-out and money-in columns.
 * Amounts are read so that **positive means money into the account** (a
 * deposit, or a payment onto a card) and negative means money out. A bank that
 * writes purchases as positive numbers needs `negate`.
 */
export type AmountColumns =
  | { kind: 'single'; column: number; negate: boolean }
  | { kind: 'split'; debit: number; credit: number }

export interface ImportMapping {
  version: 1
  hasHeader: boolean
  date: number
  dateFormat: DateFormat
  /** Joined with a space, in this order. Usually one column. */
  description: number[]
  amount: AmountColumns
  balance: number | null
  /** Rows whose cell in `column` equals one of `values` (case-insensitive) are left out, e.g. pending lines. */
  skip: { column: number; values: string[] } | null
}

/** The columns a mapping reads, so a file with fewer columns can be refused up front. */
export function columnsUsed(m: ImportMapping): number[] {
  const cols = [m.date, ...m.description]
  if (m.amount.kind === 'single') cols.push(m.amount.column)
  else cols.push(m.amount.debit, m.amount.credit)
  if (m.balance !== null) cols.push(m.balance)
  if (m.skip) cols.push(m.skip.column)
  return cols
}

const isIndex = (v: unknown): v is number => Number.isInteger(v) && (v as number) >= 0 && (v as number) < 100

/** Reads a stored mapping back, refusing anything malformed rather than guessing. */
export function decodeMapping(raw: unknown): ImportMapping | null {
  if (typeof raw !== 'object' || raw === null) return null
  const m = raw as Record<string, unknown>
  if (m.version !== 1 || typeof m.hasHeader !== 'boolean' || !isIndex(m.date)) return null
  if (!DATE_FORMATS.includes(m.dateFormat as DateFormat)) return null
  if (!Array.isArray(m.description) || m.description.length === 0 || !m.description.every(isIndex)) return null
  const a = m.amount as Record<string, unknown> | null
  let amount: AmountColumns
  if (a?.kind === 'single' && isIndex(a.column) && typeof a.negate === 'boolean') {
    amount = { kind: 'single', column: a.column, negate: a.negate }
  } else if (a?.kind === 'split' && isIndex(a.debit) && isIndex(a.credit)) {
    amount = { kind: 'split', debit: a.debit, credit: a.credit }
  } else {
    return null
  }
  if (m.balance !== null && !isIndex(m.balance)) return null
  let skip: ImportMapping['skip'] = null
  if (m.skip !== null) {
    const s = m.skip as Record<string, unknown>
    if (!isIndex(s?.column) || !Array.isArray(s.values) || !s.values.every((v) => typeof v === 'string')) return null
    skip = { column: s.column, values: s.values as string[] }
  }
  return {
    version: 1, hasHeader: m.hasHeader, date: m.date, dateFormat: m.dateFormat as DateFormat,
    description: m.description as number[], amount, balance: m.balance as number | null, skip,
  }
}
