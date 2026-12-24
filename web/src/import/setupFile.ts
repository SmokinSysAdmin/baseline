import { SWATCHES } from '../domain/catalog'
import type { AccountKind, CategoryKind } from '../domain/types'
import {
  messagesFor, validateAccount, validateCategory, type AccountDraft, type CategoryDraft,
  MAX_AMOUNT,
} from '../domain/validation'
import { cleanDescription, parseAmount } from './parse'

// Reading the accounts and categories files people fill in to move over from
// a spreadsheet. Every row is checked here, so the preview can show exactly
// what will be added, what is skipped and why.

/** The server's own limit per import. */
export const MAX_SETUP_ROWS = 500

export const ACCOUNTS_TEMPLATE =
  'Name,Type,Opening balance,Currency\r\n' +
  'Chequing,Bank,1250.50,CAD\r\n' +
  'Savings,Bank,5000.00,CAD\r\n' +
  'Visa,Card,-420.15,CAD\r\n' +
  'Wallet,Cash,60.00,CAD\r\n'

export const CATEGORIES_WITH_AMOUNTS_TEMPLATE =
  'Name,Type,Starting amount\r\n' +
  'Groceries,Spending,450.00\r\n' +
  'Clothing,Spending,120.00\r\n' +
  'Gifts,Spending,\r\n' +
  'Pay,Income,\r\n'

export const CATEGORIES_TEMPLATE =
  'Name,Type\r\n' +
  'Groceries,Spending\r\n' +
  'Clothing,Spending\r\n' +
  'Gifts,Spending\r\n' +
  'Pay,Income\r\n'

/** `update`: already in Baseline, so not added again, but its envelope amount will be set. */
export type SetupStatus = 'new' | 'update' | 'exists' | 'repeat' | 'error'

export interface SetupRow<Draft> {
  /** The row's number in the file, counting the header as row 1. */
  row: number
  name: string
  status: SetupStatus
  problems: string[]
  /** Present unless the row has problems. */
  draft: Draft | null
}

export type SetupFileResult<Draft> = { ok: true; rows: SetupRow<Draft>[] } | { ok: false; message: string }

export interface SetupContext {
  /** Names already in the household, lower-cased and trimmed. */
  names: ReadonlySet<string>
  /** Used when a row leaves the currency empty. */
  currency: string
}

const key = (name: string) => name.trim().toLowerCase()

function column(headers: string[], words: string[]): number {
  for (const w of words) {
    const at = headers.indexOf(w)
    if (at >= 0) return at
  }
  return -1
}

function readRows<Draft>(
  rows: string[][],
  context: SetupContext,
  nameWords: string[],
  read: (cells: string[], headers: string[], index: number) => { draft: Draft | null; problems: string[] },
): SetupFileResult<Draft> {
  if (rows.length < 2) return { ok: false, message: 'This file has no rows under its column names.' }
  if (rows.length - 1 > MAX_SETUP_ROWS) {
    return { ok: false, message: `This file has more than ${MAX_SETUP_ROWS} rows. Split it into smaller files.` }
  }
  const headers = rows[0].map((h) => h.trim().toLowerCase())
  const nameAt = column(headers, nameWords)
  if (nameAt < 0) return { ok: false, message: 'The file needs a "Name" column. Download the template to see the layout.' }

  const seen = new Set<string>()
  const result = rows.slice(1).map((cells, i): SetupRow<Draft> => {
    const name = cleanDescription(cells[nameAt] ?? '')
    const { draft, problems } = read(cells, headers, i)
    const row = i + 2
    if (problems.length) return { row, name, status: 'error', problems, draft: null }
    if (context.names.has(key(name))) return { row, name, status: 'exists', problems: [], draft: null }
    if (seen.has(key(name))) return { row, name, status: 'repeat', problems: [], draft: null }
    seen.add(key(name))
    return { row, name, status: 'new', problems: [], draft }
  })
  return { ok: true, rows: result }
}

const ACCOUNT_TYPES: Record<string, { kind: AccountKind; symbol: string }> = {}
for (const word of ['', 'bank', 'bank account', 'chequing', 'checking', 'savings', 'saving', 'debit', 'account'])
  ACCOUNT_TYPES[word] = { kind: 'cash', symbol: 'building.columns.fill' }
for (const word of ['cash', 'wallet'])
  ACCOUNT_TYPES[word] = { kind: 'cash', symbol: 'banknote.fill' }
for (const word of ['card', 'credit card', 'credit', 'visa', 'mastercard', 'line of credit'])
  ACCOUNT_TYPES[word] = { kind: 'card', symbol: 'creditcard.fill' }

export function readAccountsFile(rows: string[][], context: SetupContext): SetupFileResult<AccountDraft> {
  const nameWords = ['name', 'account name', 'account']
  return readRows(rows, context, nameWords, (cells, headers, index) => {
    const at = (words: string[]) => {
      const c = column(headers, words)
      return c < 0 ? '' : (cells[c] ?? '').trim()
    }
    const problems: string[] = []
    const typeWord = at(['type', 'kind', 'account type']).toLowerCase()
    const type = Object.hasOwn(ACCOUNT_TYPES, typeWord) ? ACCOUNT_TYPES[typeWord] : undefined
    if (!type) problems.push('Type must be Bank, Card or Cash.')
    const balanceText = at(['opening balance', 'balance', 'opening'])
    const balance = parseAmount(balanceText)
    if (balance === null) problems.push(`The opening balance "${cleanDescription(balanceText)}" is not an amount.`)
    const draft: AccountDraft = {
      name: cleanDescription(cells[column(headers, nameWords)] ?? ''),
      kind: type?.kind ?? 'cash',
      openingBalance: balance ?? 0,
      currencyCode: at(['currency', 'currency code']).toUpperCase() || context.currency,
      symbolName: type?.symbol ?? 'building.columns.fill',
      colorHex: SWATCHES[index % SWATCHES.length],
      sortIndex: index,
    }
    problems.push(...messagesFor(validateAccount(draft)))
    return { draft: problems.length ? null : draft, problems }
  })
}

const CATEGORY_TYPES: Record<string, CategoryKind> = {
  '': 'expense', spending: 'expense', expense: 'expense', expenses: 'expense',
  income: 'income', both: 'both',
}

export function readCategoriesFile(rows: string[][], context: SetupContext): SetupFileResult<CategoryDraft> {
  const nameWords = ['name', 'category name', 'category']
  return readRows(rows, context, nameWords, (cells, headers, index) => {
    const typeAt = column(headers, ['type', 'kind', 'category type'])
    const typeWord = (typeAt < 0 ? '' : cells[typeAt] ?? '').trim().toLowerCase()
    const kind = Object.hasOwn(CATEGORY_TYPES, typeWord) ? CATEGORY_TYPES[typeWord] : undefined
    const problems: string[] = []
    if (!kind) problems.push('Type must be Spending, Income or Both.')
    const draft: CategoryDraft = {
      name: cleanDescription(cells[column(headers, nameWords)] ?? ''),
      kind: kind ?? 'expense',
      symbolName: kind === 'income' ? 'dollarsign.circle.fill' : 'tag.fill',
      colorHex: SWATCHES[index % SWATCHES.length],
      sortIndex: index,
    }
    problems.push(...messagesFor(validateCategory(draft)))
    return { draft: problems.length ? null : draft, problems }
  })
}

// ------------------------------------------------- categories with envelope amounts

/** What an existing category is, for whether the file may set its envelope. */
export type ExistingCategory = 'envelope' | 'income' | 'system' | 'archived' | 'duplicate'

export interface CategoriesWithAmountsContext extends SetupContext {
  /** Every category the household has, by lower-cased trimmed name. */
  existing: ReadonlyMap<string, ExistingCategory>
}

export interface CategoryWithAmount {
  /** The category to add; null when it is already in Baseline. */
  category: CategoryDraft | null
  name: string
  /** What is in its envelope on the starting day; null leaves the envelope as it is. */
  startingAmount: number | null
}

const AMOUNT_WORDS = ['starting amount', 'starting balance', 'envelope', 'envelope amount', 'amount', 'balance']

const CANNOT_HOLD_MONEY: Record<Exclude<ExistingCategory, 'envelope'>, string> = {
  income: 'is an income category, so it has no envelope. Leave its starting amount empty.',
  system: 'is the built-in fallback category, so it has no envelope. Leave its starting amount empty.',
  archived: 'is archived. Restore it before setting its envelope, or leave its starting amount empty.',
  duplicate: 'matches more than one of your categories. Rename one of them first.',
}

/**
 * The categories file with an optional "Starting amount" column, so one file
 * adds the categories and fills their envelopes. A name already in Baseline is
 * not added again, but its envelope is still set when the row has an amount.
 */
export function readCategoriesWithAmounts(
  rows: string[][],
  context: CategoriesWithAmountsContext,
): SetupFileResult<CategoryWithAmount> {
  const base = readCategoriesFile(rows, context)
  if (!base.ok) return base
  const headers = rows[0].map((h) => h.trim().toLowerCase())
  const amountAt = column(headers, AMOUNT_WORDS)
  const updated = new Set<string>()

  return {
    ok: true,
    rows: base.rows.map((r): SetupRow<CategoryWithAmount> => {
      const text = amountAt < 0 ? '' : (rows[r.row - 1][amountAt] ?? '').trim()
      const problems = [...r.problems]
      const amount = text === '' ? null : parseAmount(text)
      if (text !== '' && amount === null) problems.push(`The starting amount "${cleanDescription(text)}" is not an amount.`)
      else if (amount !== null && Math.abs(amount) > MAX_AMOUNT) problems.push('The starting amount is too large.')
      const error = (more: string[] = []) => ({ ...r, status: 'error' as const, problems: [...problems, ...more], draft: null })

      if (problems.length) return error()
      if (r.status === 'new' && r.draft) {
        if (amount !== null && r.draft.kind === 'income') {
          return error(['Income categories have no envelope. Leave the starting amount empty.'])
        }
        return { ...r, draft: { category: r.draft, name: r.name, startingAmount: amount } }
      }
      if (r.status !== 'exists' || amount === null) return { ...r, draft: null }
      const k = key(r.name)
      if (updated.has(k)) return { ...r, status: 'repeat', draft: null }
      const state = context.existing.get(k) ?? 'envelope'
      if (state !== 'envelope') return error([`${r.name} ${CANNOT_HOLD_MONEY[state]}`])
      updated.add(k)
      return { ...r, status: 'update', draft: { category: null, name: r.name, startingAmount: amount } }
    }),
  }
}

/** Sorts the household's categories into what an import may do with each name. */
export function existingCategories(
  categories: readonly { name: string; kind: CategoryKind; isSystem: boolean; isArchived: boolean }[],
): Map<string, ExistingCategory> {
  const result = new Map<string, ExistingCategory>()
  for (const c of categories) {
    const k = key(c.name)
    const state: ExistingCategory = c.isSystem ? 'system' : c.kind === 'income' ? 'income' : c.isArchived ? 'archived' : 'envelope'
    result.set(k, result.has(k) ? 'duplicate' : state)
  }
  return result
}
