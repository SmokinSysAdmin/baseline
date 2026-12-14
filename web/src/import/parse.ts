import type { DateFormat, ImportMapping } from './mapping'
import { columnsUsed } from './mapping'

// Turns a bank file's rows into lines ready to review. Everything here is
// independent of the time zone: a line's date is the calendar day the bank
// printed, kept as `yyyy-MM-dd`. The iPhone app's `BankFileParser` must produce
// identical lines and fingerprints from the same file; the shared fixtures in
// `fixtures/` are the proof.

export interface ParsedLine {
  /** 1-based row number in the file, for messages. */
  row: number
  date: string
  description: string
  /** Signed cents: positive is money into the account. Never zero. */
  amount: number
  balance: number | null
  /** sha-256 hex; see `fingerprintSource`. */
  fingerprint: string
}

export interface SkippedRow {
  row: number
  reason: string
}

export interface ParseResult {
  lines: ParsedLine[]
  skipped: SkippedRow[]
}

const MONTHS = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec']

const pad = (n: number, width = 2) => String(n).padStart(width, '0')

function validDate(y: number, m: number, d: number): string | null {
  if (!(y >= 1900 && y <= 2200 && m >= 1 && m <= 12 && d >= 1)) return null
  const last = new Date(Date.UTC(y, m, 0)).getUTCDate()
  return d <= last ? `${pad(y, 4)}-${pad(m)}-${pad(d)}` : null
}

/** A bank's date text as `yyyy-MM-dd`, or null if it is not a real date in that format. */
export function parseDate(text: string, format: DateFormat): string | null {
  const s = text.trim()
  let match: RegExpMatchArray | null
  switch (format) {
    case 'yyyy-MM-dd':
      match = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/)
      return match ? validDate(+match[1], +match[2], +match[3]) : null
    case 'M/d/yyyy':
      match = s.match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/)
      return match ? validDate(+match[3], +match[1], +match[2]) : null
    case 'd/M/yyyy':
      match = s.match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/)
      return match ? validDate(+match[3], +match[2], +match[1]) : null
    case 'dd-MMM-yy': {
      // Also 09-Dec-2026: Excel writes the year in full when it saves the file again.
      match = s.match(/^(\d{1,2})-([A-Za-z]{3})-(\d{2}|\d{4})$/)
      const month = match ? MONTHS.indexOf(match[2].toLowerCase()) + 1 : 0
      const year = match ? (match[3].length === 2 ? 2000 + +match[3] : +match[3]) : 0
      return match && month ? validDate(year, month, +match[1]) : null
    }
    case 'MMM d, yyyy': {
      match = s.match(/^([A-Za-z]{3})[a-z]*\.? (\d{1,2}), (\d{4})$/)
      const month = match ? MONTHS.indexOf(match[1].toLowerCase()) + 1 : 0
      return match && month ? validDate(+match[3], month, +match[2]) : null
    }
  }
}

/**
 * A bank's amount text as signed cents. Accepts `1,489.75`, `$1,489.75`,
 * `-$18.86`, `$-18.86`, `(18.86)`, `58.0` and `625`. Empty text is 0; anything
 * else unreadable, or with more than two decimals, is null.
 */
export function parseAmount(text: string): number | null {
  let s = text.trim().replace(/\s+/g, '')
  if (s === '') return 0
  let negative = false
  if (s.startsWith('(') && s.endsWith(')')) {
    negative = true
    s = s.slice(1, -1)
  }
  s = s.replace(/^\$/, '')
  if (s.startsWith('-')) {
    negative = !negative
    s = s.slice(1)
  } else if (s.startsWith('+')) {
    s = s.slice(1)
  }
  s = s.replace(/^\$/, '').replace(/,(?=\d{3}(\D|$))/g, '')
  const match = s.match(/^(\d+)(?:\.(\d{0,2}))?$/)
  if (!match || match[1].length > 13) return null
  const cents = Number(match[1]) * 100 + Number((match[2] ?? '').padEnd(2, '0'))
  return negative ? -cents : cents
}

/** Trimmed, inner whitespace collapsed. What the reviewer sees and the payee saved. */
export const cleanDescription = (text: string): string => text.normalize('NFC').trim().replace(/\s+/g, ' ')

/** ASCII-only upper-casing, so the website and the phone can never disagree on a letter. */
const upperASCII = (text: string): string => text.replace(/[a-z]/g, (c) => c.toUpperCase())

/**
 * What a line's fingerprint is the sha-256 of. `occurrence` tells apart
 * identical lines in one file (two $5 coffees at the same shop on one day): the
 * first is 0, the next 1. Version-prefixed so the recipe can change later
 * without colliding with old fingerprints.
 */
export const fingerprintSource = (date: string, amount: number, description: string, occurrence: number): string =>
  `v1|${date}|${amount}|${upperASCII(description)}|${occurrence}`

export async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, '0')).join('')
}

/** Identifies a file's layout: its header row, or for a file without one its column count. */
export function headerSignature(rows: string[][], hasHeader: boolean): string {
  if (!hasHeader) return `columns:${rows[0]?.length ?? 0}`
  return (rows[0] ?? []).map((cell) => cleanDescription(cell).toLowerCase()).join('|').slice(0, MAX_SIGNATURE)
}

/** The database allows 2000 characters; no real header row comes close. */
export const MAX_SIGNATURE = 1000

/** One row read with a mapping, before fingerprinting. */
export type ReadRow =
  | { ok: true; date: string; amount: number; description: string; balance: number | null }
  | { ok: false; reason: string; quiet?: boolean }

/**
 * Reads one row. `quiet` marks rows left out on purpose (pending lines),
 * as opposed to rows that could not be read.
 */
export function readRow(cells: readonly string[], mapping: ImportMapping): ReadRow {
  const needed = Math.max(...columnsUsed(mapping)) + 1
  if (cells.length < needed) return { ok: false, reason: 'This row has too few columns.' }
  if (mapping.skip) {
    const values = mapping.skip.values.map((v) => v.trim().toLowerCase())
    if (values.includes(cells[mapping.skip.column].trim().toLowerCase())) {
      return { ok: false, reason: `Left out: ${cleanDescription(cells[mapping.skip.column])}.`, quiet: true }
    }
  }
  const date = parseDate(cells[mapping.date], mapping.dateFormat)
  if (!date) return { ok: false, reason: `The date "${cleanDescription(cells[mapping.date])}" could not be read.` }
  let amount: number | null
  if (mapping.amount.kind === 'single') {
    const value = parseAmount(cells[mapping.amount.column])
    amount = value === null ? null : mapping.amount.negate ? -value : value
  } else {
    const debit = parseAmount(cells[mapping.amount.debit])
    const credit = parseAmount(cells[mapping.amount.credit])
    amount = debit === null || credit === null ? null : Math.abs(credit) - Math.abs(debit)
  }
  if (amount === null) return { ok: false, reason: 'The amount could not be read.' }
  if (amount === 0) return { ok: false, reason: 'No amount in this account\'s columns (zero, or only in another currency).' }
  const description = cleanDescription(mapping.description.map((c) => cells[c]).filter((t) => t.trim()).join(' '))
  const balanceText = mapping.balance === null ? '' : cells[mapping.balance].trim()
  const balance = balanceText === '' ? null : parseAmount(balanceText)
  return { ok: true, date, amount, description, balance }
}

export async function parseRows(rows: string[][], mapping: ImportMapping): Promise<ParseResult> {
  const seen = new Map<string, number>()
  const lines: ParsedLine[] = []
  const skipped: SkippedRow[] = []

  for (let i = mapping.hasHeader ? 1 : 0; i < rows.length; i += 1) {
    const row = i + 1
    const read = readRow(rows[i], mapping)
    if (!read.ok) {
      skipped.push({ row, reason: read.reason })
      continue
    }
    const { date, amount, description, balance } = read
    const key = fingerprintSource(date, amount, description, 0)
    const occurrence = seen.get(key) ?? 0
    seen.set(key, occurrence + 1)
    lines.push({
      row, date, description, amount, balance,
      fingerprint: await sha256Hex(fingerprintSource(date, amount, description, occurrence)),
    })
  }
  return { lines, skipped }
}
