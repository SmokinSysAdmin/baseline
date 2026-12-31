import { contains, monthContains, rangeFor, compareMonths, sameMonth } from './calendar'
import { fraction, sum } from './money'
import type {
  Account, Budget, BudgetLimit, DateRange, DateRangeScope, MonthKey, Transaction, TransactionKind,
} from './types'
import { signedAmount, UNCATEGORIZED } from './types'

// Ports of the app's calculators (Baseline/Domain/Calculations), so the web
// shows exactly the figures the phones do.

// MARK: - Balances

export const balanceOf = (account: Account, transactions: readonly Transaction[]): number =>
  account.openingBalance + sum(transactions.filter((t) => t.accountID === account.id).map(signedAmount))

/** One total per currency: amounts in different currencies are never added together. */
export function totalsByCurrency(accounts: readonly Account[], transactions: readonly Transaction[]): Map<string, number> {
  const totals = new Map<string, number>()
  for (const account of accounts) {
    totals.set(account.currencyCode, (totals.get(account.currencyCode) ?? 0) + balanceOf(account, transactions))
  }
  return totals
}

// MARK: - Budgets

export const NEAR_LIMIT_THRESHOLD = 0.8

export type LineState = 'under' | 'nearLimit' | 'over'

export interface BudgetLine {
  categoryID: string
  categoryName: string
  symbolName: string
  colorHex: string
  limit: number
  spent: number
  remaining: number
  fraction: number
  state: LineState
}

export interface BudgetReport {
  budgetID: string
  budgetName: string
  month: MonthKey
  totalLimit: number | null
  totalSpent: number
  totalRemaining: number | null
  lines: BudgetLine[]
  overallState: LineState
}

export function budgetIsActive(budget: Budget, month: MonthKey): boolean {
  if (!budget.isActive) return false
  if (!budget.repeatsMonthly) return sameMonth(month, budget.startMonth)
  if (compareMonths(month, budget.startMonth) < 0) return false
  return budget.endMonth ? compareMonths(month, budget.endMonth) <= 0 : true
}

const lineState = (spent: number, limit: number): LineState =>
  spent > limit ? 'over' : fraction(spent, limit) >= NEAR_LIMIT_THRESHOLD ? 'nearLimit' : 'under'

const limitOrdering = (a: BudgetLimit, b: BudgetLimit): number =>
  a.sortIndex - b.sortIndex || (a.categoryName < b.categoryName ? -1 : a.categoryName > b.categoryName ? 1 : 0)

export function budgetReport(budget: Budget, month: MonthKey, transactions: readonly Transaction[]): BudgetReport | null {
  if (!budgetIsActive(budget, month)) return null
  const spentByCategory = new Map<string, number>()
  for (const t of transactions) {
    if (t.kind !== 'expense' || !t.categoryID || !monthContains(month, t.date)) continue
    spentByCategory.set(t.categoryID, (spentByCategory.get(t.categoryID) ?? 0) + t.amount)
  }
  const valid = budget.limits.filter((l) => l.categoryID !== null).sort(limitOrdering)
  const lines: BudgetLine[] = valid.map((l) => {
    const spent = spentByCategory.get(l.categoryID!) ?? 0
    return {
      categoryID: l.categoryID!,
      categoryName: l.categoryName,
      symbolName: l.categorySymbolName,
      colorHex: l.categoryColorHex,
      limit: l.limit,
      spent,
      remaining: l.limit - spent,
      fraction: fraction(spent, l.limit),
      state: lineState(spent, l.limit),
    }
  })
  const totalSpent = sum(lines.map((l) => l.spent))
  const totalLimit = budget.totalLimit ?? (valid.length === 0 ? null : sum(valid.map((l) => l.limit)))
  return {
    budgetID: budget.id,
    budgetName: budget.name,
    month,
    totalLimit,
    totalSpent,
    totalRemaining: totalLimit === null ? null : totalLimit - totalSpent,
    lines,
    overallState: lines.some((l) => l.state === 'over') ? 'over'
      : lines.some((l) => l.state === 'nearLimit') ? 'nearLimit' : 'under',
  }
}

// MARK: - Cash flow

export interface CashflowSummary {
  income: number
  expenses: number
  net: number
  /** null when there was no income. */
  savingsRate: number | null
}

export function cashflow(transactions: readonly Transaction[], range: DateRange): CashflowSummary {
  const matching = transactions.filter((t) => contains(range, t.date))
  const income = sum(matching.filter((t) => t.kind === 'income').map((t) => t.amount))
  const expenses = sum(matching.filter((t) => t.kind === 'expense').map((t) => t.amount))
  const net = income - expenses
  return { income, expenses, net, savingsRate: income === 0 ? null : net / income }
}

export interface CashflowBucket {
  range: DateRange
  summary: CashflowSummary
}

/** Consecutive buckets covering `range`, including empty ones. */
export function cashflowBuckets(
  transactions: readonly Transaction[], range: DateRange, scope: DateRangeScope, firstWeekday = 1,
): CashflowBucket[] {
  const buckets: CashflowBucket[] = []
  let cursor = range.start
  while (cursor < range.end) {
    const bucket = rangeFor(scope, cursor, firstWeekday)
    buckets.push({ range: bucket, summary: cashflow(transactions, bucket) })
    if (bucket.end <= cursor) break
    cursor = bucket.end
  }
  return buckets
}

// MARK: - Spending by category

export interface CategorySlice {
  categoryID: string | null
  categoryName: string
  symbolName: string
  colorHex: string
  amount: number
  share: number
}

export interface CategoryBreakdown {
  total: number
  slices: CategorySlice[]
}

export function categoryBreakdown(
  transactions: readonly Transaction[], kind: TransactionKind, range: DateRange,
): CategoryBreakdown {
  const matching = transactions.filter((t) => t.kind === kind && contains(range, t.date))
  const total = sum(matching.map((t) => t.amount))
  const groups = new Map<string | null, Transaction[]>()
  for (const t of matching) groups.set(t.categoryID, [...(groups.get(t.categoryID) ?? []), t])
  const slices = [...groups].map(([categoryID, group]): CategorySlice => {
    const amount = sum(group.map((t) => t.amount))
    const first = group[0]
    return categoryID === null
      ? { categoryID, categoryName: UNCATEGORIZED.name, symbolName: '', colorHex: '', amount, share: fraction(amount, total) }
      : {
          categoryID,
          categoryName: first.categoryName,
          symbolName: first.categorySymbolName,
          colorHex: first.categoryColorHex,
          amount,
          share: fraction(amount, total),
        }
  })
  slices.sort((a, b) => b.amount - a.amount || (a.categoryName < b.categoryName ? -1 : a.categoryName > b.categoryName ? 1 : 0))
  return { total, slices }
}

/** The household's main currency: the first account in use's, so every page agrees. */
export function ledgerCurrency(accounts: readonly Account[]): string {
  return (accounts.find((a) => !a.isArchived) ?? accounts[0])?.currencyCode ?? 'USD'
}
