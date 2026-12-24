import type { DateFormat, ImportMapping } from './mapping'
import { DATE_FORMATS } from './mapping'
import { headerSignature, parseDate } from './parse'

// The banks Baseline recognises without asking, and a best guess for any other
// file. A household's saved layouts (import_profiles) are checked before these,
// so a family can override a built-in bank.

export interface BankPreset {
  id: string
  name: string
  /** Matches the file's `headerSignature`, or for a file without headers, decides from the rows. */
  matches: (signature: string, rows: string[][]) => boolean
  mapping: ImportMapping
}

const base = { version: 1, balance: null, skip: null } as const

export const BANK_PRESETS: readonly BankPreset[] = [
  {
    id: 'rcu',
    name: 'RCU',
    // No header row: date, description, (blank), money out, money in, balance.
    matches: (signature, rows) =>
      signature === 'columns:6' && guessDateFormat([rows[0]?.[0] ?? '']) !== null,
    mapping: {
      ...base, hasHeader: false, date: 0, dateFormat: 'dd-MMM-yy', description: [1],
      amount: { kind: 'split', debit: 3, credit: 4 }, balance: 5,
    },
  },
  {
    id: 'rcu-with-account',
    name: 'RCU',
    // The same file with the account number left in the first column.
    matches: (signature, rows) =>
      signature === 'columns:7' && guessDateFormat([rows[0]?.[1] ?? '']) !== null,
    mapping: {
      ...base, hasHeader: false, date: 1, dateFormat: 'dd-MMM-yy', description: [2],
      amount: { kind: 'split', debit: 4, credit: 5 }, balance: 6,
    },
  },
  {
    id: 'acu',
    name: 'ACU',
    matches: (signature) => signature === 'unique id|date|description|amount|balance',
    mapping: {
      ...base, hasHeader: true, date: 1, dateFormat: 'MMM d, yyyy', description: [2],
      amount: { kind: 'single', column: 3, negate: false }, balance: 4,
    },
  },
  {
    id: 'scotia-visa',
    name: 'Scotiabank Visa',
    // Purchases are positive and payments negative, the reverse of the others.
    matches: (signature) =>
      signature === 'filter|date|description|sub-description|status|type of transaction|amount|associated card number',
    mapping: {
      ...base, hasHeader: true, date: 1, dateFormat: 'yyyy-MM-dd', description: [2],
      amount: { kind: 'single', column: 6, negate: true }, skip: { column: 4, values: ['pending'] },
    },
  },
  {
    id: 'rbc-visa',
    name: 'RBC Visa',
    matches: (signature) =>
      signature === 'account type|account number|transaction date|cheque number|description 1|description 2|cad$|usd$',
    mapping: {
      ...base, hasHeader: true, date: 2, dateFormat: 'M/d/yyyy', description: [4],
      amount: { kind: 'single', column: 6, negate: false },
    },
  },
  {
    id: 'pc-financial',
    name: 'PC Financial',
    matches: (signature) => signature === 'description|type|card holder name|date|time|amount',
    mapping: {
      ...base, hasHeader: true, date: 3, dateFormat: 'M/d/yyyy', description: [0],
      amount: { kind: 'single', column: 5, negate: false },
    },
  },
]

/**
 * Which built-in bank wrote this file, trying with and without a header row.
 * The returned mapping's date format is checked against the file itself:
 * opening a bank file in Excel and saving it rewrites every date (Scotia's
 * `2026-12-04` becomes `12/4/2026`), so the bank's usual format is only the
 * first guess.
 */
export function detectPreset(rows: string[][]): BankPreset | null {
  const withHeader = headerSignature(rows, true)
  const without = headerSignature(rows, false)
  const preset = BANK_PRESETS.find((p) => p.matches(p.mapping.hasHeader ? withHeader : without, rows))
  if (!preset) return null
  const dates = rows.slice(preset.mapping.hasHeader ? 1 : 0).map((r) => r[preset.mapping.date] ?? '')
  const dateFormat = guessDateFormat(dates, preset.mapping.dateFormat) ?? preset.mapping.dateFormat
  return dateFormat === preset.mapping.dateFormat ? preset : { ...preset, mapping: { ...preset.mapping, dateFormat } }
}

/** The column whose name is one of `words`, else the first that contains one, trying the words in order. */
function find(headers: string[], words: string[]): number {
  for (const w of words) {
    const exact = headers.indexOf(w)
    if (exact >= 0) return exact
  }
  for (const w of words) {
    const partial = headers.findIndex((h) => h.includes(w))
    if (partial >= 0) return partial
  }
  return -1
}

/**
 * The date format that reads every sampled value: `preferred` if it does,
 * otherwise the first in DATE_FORMATS that does. Month-first wins over
 * day-first when both fit, as the Canadian banks above all write month-first.
 */
export function guessDateFormat(values: string[], preferred?: DateFormat): DateFormat | null {
  const sample = values.filter((v) => v.trim()).slice(0, 200)
  if (sample.length === 0) return null
  const readsAll = (f: DateFormat) => sample.every((v) => parseDate(v, f) !== null)
  if (preferred && readsAll(preferred)) return preferred
  return DATE_FORMATS.find(readsAll) ?? null
}

/**
 * A starting point for a file from a bank Baseline does not know. Always
 * shown to the person to check, never used silently. Null when the file has
 * no recognisable header row.
 */
export function guessMapping(rows: string[][]): ImportMapping | null {
  if (rows.length < 2) return null
  const headers = rows[0].map((h) => h.trim().toLowerCase())
  const date = find(headers, ['transaction date', 'posted date', 'date'])
  const description = find(headers, ['description', 'payee', 'merchant', 'details', 'memo', 'name'])
  const debit = find(headers, ['debit', 'withdrawal', 'money out', 'paid out'])
  const credit = find(headers, ['credit', 'deposit', 'money in', 'paid in'])
  const amount = find(headers, ['amount', 'cad$', 'cad'])
  const balance = find(headers, ['balance'])
  if (date < 0 || description < 0) return null
  const dateFormat = guessDateFormat(rows.slice(1).map((r) => r[date] ?? ''))
  if (!dateFormat) return null
  let amountColumns: ImportMapping['amount']
  if (debit >= 0 && credit >= 0 && debit !== credit) amountColumns = { kind: 'split', debit, credit }
  else if (amount >= 0) amountColumns = { kind: 'single', column: amount, negate: false }
  else return null
  return {
    version: 1, hasHeader: true, date, dateFormat, description: [description],
    amount: amountColumns, balance: balance >= 0 ? balance : null, skip: null,
  }
}
