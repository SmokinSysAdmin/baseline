// The ledger as the screens see it: one shape per table, mirroring the iPhone
// app's snapshot types (Baseline/Domain/Snapshots). Amounts are integer
// minor units (cents), always non-negative; direction comes from `kind`.

export type TransactionKind = 'expense' | 'income'
export type CategoryKind = 'expense' | 'income' | 'both'
export type AccountKind = 'cash' | 'card'
export type Cadence = 'weekly' | 'biweekly' | 'monthly' | 'yearly'

export interface Account {
  id: string
  name: string
  kind: AccountKind
  openingBalance: number
  currencyCode: string
  symbolName: string
  colorHex: string
  sortIndex: number
  isArchived: boolean
}

export interface Category {
  id: string
  name: string
  kind: CategoryKind
  symbolName: string
  colorHex: string
  isSystem: boolean
  sortIndex: number
  isArchived: boolean
}

export interface Transaction {
  id: string
  amount: number
  kind: TransactionKind
  date: Date
  note: string
  payee: string
  accountID: string | null
  accountName: string
  categoryID: string | null
  categoryName: string
  categorySymbolName: string
  categoryColorHex: string
  currencyCode: string
  originRuleID: string | null
}

export interface RecurringRule {
  id: string
  name: string
  amount: number
  kind: TransactionKind
  cadence: Cadence
  anchorDate: Date
  occurrenceIndex: number
  nextDueDate: Date
  endDate: Date | null
  isActive: boolean
  autoPost: boolean
  note: string
  accountID: string | null
  categoryID: string | null
}

export interface MonthKey {
  year: number
  /** 1-based. */
  month: number
}

export interface BudgetLimit {
  id: string
  limit: number
  categoryID: string | null
  categoryName: string
  categorySymbolName: string
  categoryColorHex: string
  sortIndex: number
}

export interface Budget {
  id: string
  name: string
  startMonth: MonthKey
  endMonth: MonthKey | null
  repeatsMonthly: boolean
  totalLimit: number | null
  colorHex: string
  isActive: boolean
  limits: BudgetLimit[]
}

/** A half-open span: `start <= d < end`. */
export interface DateRange {
  start: Date
  end: Date
}

export type DateRangeScope = 'week' | 'month' | 'year'

export const signOf = (kind: TransactionKind): 1 | -1 => (kind === 'income' ? 1 : -1)

export const signedAmount = (t: Pick<Transaction, 'amount' | 'kind'>): number => t.amount * signOf(t.kind)

export const categoryAllows = (category: CategoryKind, kind: TransactionKind): boolean =>
  category === 'both' || category === kind

export const UNCATEGORIZED = { name: 'Uncategorized', symbolName: 'tag.fill', colorHex: '#5C6B6E' }
export const UNASSIGNED_ACCOUNT_NAME = 'Unassigned'
