import type { Category, TransactionKind } from '../domain/types'
import { categoryAllows } from '../domain/types'
import type { ParsedLine } from './parse'

// The import review screen's state, kept as plain immutable data so every
// action (tick a range, categorise the ticked lines, mark them as transfers)
// is a pure function that can be tested without a browser.

export interface ReviewLine {
  line: ParsedLine
  /** Already in this account from an earlier import: shown, never imported again. */
  duplicate: boolean
  include: boolean
  /** Money in is income unless marked as a transfer; money out is an expense unless marked as a transfer. */
  transfer: boolean
  categoryID: string | null
}

export function buildReview(lines: readonly ParsedLine[], existingFingerprints: ReadonlySet<string>): ReviewLine[] {
  return lines.map((line) => {
    const duplicate = existingFingerprints.has(line.fingerprint)
    return { line, duplicate, include: !duplicate, transfer: false, categoryID: null }
  })
}

export const kindOf = (r: Pick<ReviewLine, 'line' | 'transfer'>): TransactionKind =>
  r.line.amount > 0 ? (r.transfer ? 'transfer_in' : 'income') : r.transfer ? 'transfer_out' : 'expense'

/** Fingerprints of the lines between two clicked rows, inclusive, for shift-click. */
export function rangeBetween(rows: readonly ReviewLine[], from: string, to: string): string[] {
  const a = rows.findIndex((r) => r.line.fingerprint === from)
  const b = rows.findIndex((r) => r.line.fingerprint === to)
  if (a < 0 || b < 0) return []
  const [start, end] = a <= b ? [a, b] : [b, a]
  return rows.slice(start, end + 1).filter((r) => !r.duplicate).map((r) => r.line.fingerprint)
}

export interface BulkResult {
  rows: ReviewLine[]
  /** Ticked lines the change could not apply to: an income category on money out. */
  notApplied: number
}

/**
 * Gives every ticked line the category, if the category suits it: an income
 * category only goes on money in. A spending category on money in is a refund. A transfer given a category stops being a
 * transfer. Lines it does not suit are counted, not changed.
 */
export function applyCategory(rows: readonly ReviewLine[], selected: ReadonlySet<string>, category: Category): BulkResult {
  let notApplied = 0
  const next = rows.map((r) => {
    if (!selected.has(r.line.fingerprint) || r.duplicate) return r
    if (!categoryAllows(category.kind, kindOf({ line: r.line, transfer: false }))) {
      notApplied += 1
      return r
    }
    return { ...r, categoryID: category.id, transfer: false, include: true }
  })
  return { rows: next, notApplied }
}

export function applyTransfer(rows: readonly ReviewLine[], selected: ReadonlySet<string>, transfer: boolean): ReviewLine[] {
  return rows.map((r) =>
    selected.has(r.line.fingerprint) && !r.duplicate
      ? { ...r, transfer, categoryID: transfer ? null : r.categoryID, include: true }
      : r)
}

export function applyInclude(rows: readonly ReviewLine[], selected: ReadonlySet<string>, include: boolean): ReviewLine[] {
  return rows.map((r) => (selected.has(r.line.fingerprint) && !r.duplicate ? { ...r, include } : r))
}

export function setLine(rows: readonly ReviewLine[], fingerprint: string, change: Partial<Pick<ReviewLine, 'categoryID' | 'transfer' | 'include'>>): ReviewLine[] {
  return rows.map((r) => {
    if (r.line.fingerprint !== fingerprint || r.duplicate) return r
    const merged = { ...r, ...change }
    return merged.transfer ? { ...merged, categoryID: null } : merged
  })
}

export interface ReviewSummary {
  toImport: number
  duplicates: number
  leftOut: number
  /** Included lines with neither a category nor a transfer mark. They are saved as Uncategorized. */
  uncategorized: number
  transfers: number
}

export function summarise(rows: readonly ReviewLine[]): ReviewSummary {
  const included = rows.filter((r) => r.include && !r.duplicate)
  return {
    toImport: included.length,
    duplicates: rows.filter((r) => r.duplicate).length,
    leftOut: rows.filter((r) => !r.include && !r.duplicate).length,
    uncategorized: included.filter((r) => !r.transfer && !r.categoryID).length,
    transfers: included.filter((r) => r.transfer).length,
  }
}

/** A `yyyy-MM-dd` bank date as midday local time, so no time zone can move it to another day. */
export function bankDate(date: string): Date {
  const [y, m, d] = date.split('-').map(Number)
  return new Date(y, m - 1, d, 12)
}

export interface ImportRow {
  id: string
  household_id: string
  amount_minor_units: number
  kind: TransactionKind
  date: string
  note: string
  payee: string
  currency_code: string
  account_id: string
  category_id: string | null
  is_reconciled: false
  import_fingerprint: string
}

/**
 * The rows to insert. A line left without a category is filed under the
 * household's Uncategorized category, so it is never silently dropped and
 * can be sorted out later.
 */
export function toImportRows(
  rows: readonly ReviewLine[],
  target: { householdID: string; accountID: string; currencyCode: string; uncategorizedID: string | null },
  newID: () => string = () => crypto.randomUUID(),
): ImportRow[] {
  return rows
    .filter((r) => r.include && !r.duplicate)
    .map((r) => ({
      id: newID(),
      household_id: target.householdID,
      amount_minor_units: Math.abs(r.line.amount),
      kind: kindOf(r),
      date: bankDate(r.line.date).toISOString(),
      note: '',
      payee: r.line.description.slice(0, 120),
      currency_code: target.currencyCode,
      account_id: target.accountID,
      category_id: r.transfer ? null : r.categoryID ?? target.uncategorizedID,
      is_reconciled: false,
      import_fingerprint: r.line.fingerprint,
    }))
}
