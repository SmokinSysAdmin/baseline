import type { DateFormat, ImportMapping } from './mapping'
import { parseAmount, readRow, type ReadRow } from './parse'
import { guessDateFormat, guessMapping } from './presets'

// The visual column matcher's model: one role per column of the file, which
// becomes an ImportMapping once it makes sense. The mapping is what is saved.

export type ColumnRole = 'ignore' | 'date' | 'description' | 'amount' | 'moneyOut' | 'moneyIn' | 'balance'

export const ROLE_LABELS: Record<ColumnRole, string> = {
  ignore: 'Ignore',
  date: 'Date',
  description: 'Description',
  amount: 'Amount',
  moneyOut: 'Money out',
  moneyIn: 'Money in',
  balance: 'Balance',
}

export const ROLES: readonly ColumnRole[] = ['ignore', 'date', 'description', 'amount', 'moneyOut', 'moneyIn', 'balance']

/** The settings that are not a column's role. */
export interface LayoutOptions {
  hasHeader: boolean
  dateFormat: DateFormat
  /** Purchases are written as positive numbers (one amount column only). */
  negate: boolean
  skip: ImportMapping['skip']
}

export function rolesFromMapping(m: ImportMapping, columnCount: number): ColumnRole[] {
  const width = Math.max(columnCount, ...columnsOf(m).map((c) => c + 1))
  const roles: ColumnRole[] = Array.from({ length: width }, () => 'ignore')
  roles[m.date] = 'date'
  for (const c of m.description) roles[c] = 'description'
  if (m.amount.kind === 'single') roles[m.amount.column] = 'amount'
  else {
    roles[m.amount.debit] = 'moneyOut'
    roles[m.amount.credit] = 'moneyIn'
  }
  if (m.balance !== null) roles[m.balance] = 'balance'
  return roles
}

function columnsOf(m: ImportMapping): number[] {
  const cols = [m.date, ...m.description]
  if (m.amount.kind === 'single') cols.push(m.amount.column)
  else cols.push(m.amount.debit, m.amount.credit)
  if (m.balance !== null) cols.push(m.balance)
  return cols
}

export type RolesResult = { ok: true; mapping: ImportMapping } | { ok: false; problems: string[] }

/** The mapping these roles describe, or what still needs choosing, in words. */
export function mappingFromRoles(roles: readonly ColumnRole[], options: LayoutOptions): RolesResult {
  const where = (role: ColumnRole) => roles.flatMap((r, i) => (r === role ? [i] : []))
  const date = where('date')
  const description = where('description')
  const amount = where('amount')
  const out = where('moneyOut')
  const into = where('moneyIn')
  const balance = where('balance')
  const problems: string[] = []

  if (date.length === 0) problems.push('Choose a date column.')
  if (date.length > 1) problems.push('Only one column can be the date.')
  if (description.length === 0) problems.push('Choose a description column.')
  if (amount.length > 0 && (out.length > 0 || into.length > 0)) {
    problems.push('Use one amount column, or money out and money in, not both.')
  } else if (amount.length > 1) {
    problems.push('Only one column can be the amount.')
  } else if (amount.length === 0) {
    if (out.length === 0 && into.length === 0) problems.push('Choose an amount column, or money out and money in.')
    else if (into.length === 0) problems.push('Money out needs a money-in column too.')
    else if (out.length === 0) problems.push('Money in needs a money-out column too.')
    if (out.length > 1) problems.push('Only one column can be money out.')
    if (into.length > 1) problems.push('Only one column can be money in.')
  }
  if (balance.length > 1) problems.push('Only one column can be the balance.')
  if (problems.length) return { ok: false, problems }

  const skip = options.skip && options.skip.column < roles.length ? options.skip : null
  return {
    ok: true,
    mapping: {
      version: 1,
      hasHeader: options.hasHeader,
      date: date[0],
      dateFormat: options.dateFormat,
      description,
      amount: amount.length
        ? { kind: 'single', column: amount[0], negate: options.negate }
        : { kind: 'split', debit: out[0], credit: into[0] },
      balance: balance[0] ?? null,
      skip,
    },
  }
}

export interface ContentGuess {
  hasHeader: boolean
  dateFormat: DateFormat
  roles: ColumnRole[]
}

const looksLikeDate = (text: string) => text.trim() !== '' && guessDateFormat([text]) !== null

/**
 * A starting point for a bank Baseline has never seen, from the column names
 * if the file has them, otherwise from what the columns hold. Always shown to
 * the person to check.
 */
export function guessFromContent(rows: readonly string[][]): ContentGuess {
  const width = Math.max(0, ...rows.map((r) => r.length))
  const hasHeader = rows.length > 1 && !rows[0].some(looksLikeDate) && rows.slice(1, 6).some((r) => r.some(looksLikeDate))

  const named = hasHeader ? guessMapping(rows as string[][]) : null
  if (named) return { hasHeader, dateFormat: named.dateFormat, roles: rolesFromMapping(named, width) }

  const data = rows.slice(hasHeader ? 1 : 0, 200)
  const columns = Array.from({ length: width }, (_, c) => data.map((r) => (r[c] ?? '').trim()))
  const roles: ColumnRole[] = Array.from({ length: width }, () => 'ignore')
  let dateFormat: DateFormat = 'M/d/yyyy'

  const dateColumn = columns.findIndex((values) => {
    const filled = values.filter(Boolean)
    return filled.length > 0 && filled.length === values.length && guessDateFormat(filled) !== null
  })
  if (dateColumn >= 0) {
    roles[dateColumn] = 'date'
    dateFormat = guessDateFormat(columns[dateColumn]) ?? dateFormat
  }

  const numeric: number[] = []
  const text: number[] = []
  const empty = new Set<number>()
  columns.forEach((values, c) => {
    if (c === dateColumn) return
    const filled = values.filter(Boolean)
    if (filled.length === 0) {
      empty.add(c)
      return
    }
    if (filled.every((v) => parseAmount(v) !== null)) numeric.push(c)
    else text.push(c)
  })

  // The description varies from line to line; a column repeating one value
  // (an account number, a card type) is left alone.
  const distinct = (c: number) => new Set(columns[c]).size
  const averageLength = (c: number) => columns[c].reduce((n, v) => n + v.length, 0) / Math.max(1, columns[c].length)
  const description = [...text].sort((a, b) => distinct(b) - distinct(a) || averageLength(b) - averageLength(a))[0]
  if (description !== undefined) roles[description] = 'description'

  const isFull = (c: number) => columns[c].every(Boolean)
  const sparse = numeric.filter((c) => !isFull(c))
  // Money out and money in, where the sample happens to hold only one kind:
  // one part-filled column beside an empty one. Money out comes first.
  if (sparse.length === 1 && (empty.has(sparse[0] + 1) || empty.has(sparse[0] - 1))) {
    const pair = empty.has(sparse[0] + 1) ? [sparse[0], sparse[0] + 1] : [sparse[0] - 1, sparse[0]]
    sparse.splice(0, 1, ...pair)
  }
  if (sparse.length >= 2) {
    roles[sparse[0]] = 'moneyOut'
    roles[sparse[1]] = 'moneyIn'
    const balance = numeric.find((c) => c > sparse[1] && isFull(c))
    if (balance !== undefined) roles[balance] = 'balance'
  } else if (numeric.length > 0) {
    roles[numeric[0]] = 'amount'
    const balance = numeric.find((c) => c > numeric[0] && isFull(c))
    if (balance !== undefined) roles[balance] = 'balance'
  }
  return { hasHeader, dateFormat, roles }
}

export type PreviewRow = { row: number } & ReadRow

/** The first `count` data rows as they will be read. */
export function previewRows(rows: readonly string[][], mapping: ImportMapping, count: number): PreviewRow[] {
  const start = mapping.hasHeader ? 1 : 0
  return rows.slice(start, start + count).map((cells, i) => ({ row: start + i + 1, ...readRow(cells, mapping) }))
}

/** What the column matcher edits: a role per column plus the other settings. */
export interface LayoutDraft {
  roles: ColumnRole[]
  options: LayoutOptions
}

export const fileWidth = (rows: readonly string[][]) => Math.max(0, ...rows.slice(0, 200).map((r) => r.length))

export function draftFromMapping(m: ImportMapping, rows: readonly string[][]): LayoutDraft {
  return {
    roles: rolesFromMapping(m, fileWidth(rows)),
    options: {
      hasHeader: m.hasHeader, dateFormat: m.dateFormat,
      negate: m.amount.kind === 'single' && m.amount.negate, skip: m.skip,
    },
  }
}

export function draftFromGuess(rows: readonly string[][]): LayoutDraft {
  const guess = guessFromContent(rows)
  return { roles: guess.roles, options: { hasHeader: guess.hasHeader, dateFormat: guess.dateFormat, negate: false, skip: null } }
}
