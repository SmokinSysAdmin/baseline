import { describe, expect, it } from 'vitest'
import { balanceOf, budgetIsActive, budgetReport, cashflow, cashflowBuckets, categoryBreakdown, totalsByCurrency } from './calculators'
import { applyFilter, emptyCriteria, groupByDay } from './ledger'
import { formatAmount, parseAmount } from './money'
import { rangeFor, shifted } from './calendar'
import type { Account, Budget, Transaction } from './types'

const d = (y: number, m: number, day: number, h = 12) => new Date(y, m - 1, day, h)

let seq = 0
const tx = (over: Partial<Transaction>): Transaction => ({
  id: `00000000-0000-0000-0000-${String(++seq).padStart(12, '0')}`,
  amount: 1000, kind: 'expense', date: d(2027, 3, 10), note: '', payee: '',
  accountID: 'a1', accountName: 'Cash', categoryID: 'food', categoryName: 'Food',
  categorySymbolName: 'fork.knife', categoryColorHex: '#E8A33D', currencyCode: 'USD', originRuleID: null,
  isReconciled: true, importFingerprint: null, transferPeerID: null,
  ...over,
})

const account = (over: Partial<Account> = {}): Account => ({
  id: 'a1', name: 'Cash', kind: 'cash', openingBalance: 5000, currencyCode: 'USD',
  symbolName: 'banknote', colorHex: '#2F8E95', sortIndex: 0, isArchived: false, ...over,
})

const budget = (over: Partial<Budget> = {}): Budget => ({
  id: 'b1', name: 'Monthly', startMonth: { year: 2027, month: 1 }, endMonth: null, repeatsMonthly: true,
  totalLimit: null, colorHex: '#2F8E95', isActive: true,
  limits: [{ id: 'l1', limit: 10000, categoryID: 'food', categoryName: 'Food', categorySymbolName: '', categoryColorHex: '', sortIndex: 0 }],
  ...over,
})

describe('balances', () => {
  it('adds income and subtracts expenses from the opening balance', () => {
    const list = [tx({ amount: 1500 }), tx({ amount: 700, kind: 'income' }), tx({ accountID: 'other' })]
    expect(balanceOf(account(), list)).toBe(5000 - 1500 + 700)
  })

  it('keeps one total per currency', () => {
    const totals = totalsByCurrency([account(), account({ id: 'a2', currencyCode: 'CAD', openingBalance: 100 })], [])
    expect(Object.fromEntries(totals)).toEqual({ USD: 5000, CAD: 100 })
  })
})

describe('budgets', () => {
  const march = { year: 2027, month: 3 }

  it('treats spending exactly at the limit as near, not over', () => {
    const report = budgetReport(budget(), march, [tx({ amount: 10000 })])!
    expect(report.lines[0].state).toBe('nearLimit')
    expect(budgetReport(budget(), march, [tx({ amount: 10001 })])!.lines[0].state).toBe('over')
  })

  it('counts the 80% threshold as near and one cent below as under', () => {
    expect(budgetReport(budget(), march, [tx({ amount: 8000 })])!.lines[0].state).toBe('nearLimit')
    expect(budgetReport(budget(), march, [tx({ amount: 7999 })])!.lines[0].state).toBe('under')
  })

  it('ignores income, other months and the first instant of next month', () => {
    const report = budgetReport(budget(), march, [
      tx({ kind: 'income' }), tx({ date: d(2027, 2, 28) }), tx({ date: new Date(2027, 3, 1, 0, 0, 0) }),
      tx({ date: new Date(2027, 2, 1, 0, 0, 0), amount: 1 }),
    ])!
    expect(report.totalSpent).toBe(1)
  })

  it('drops orphaned limits and lets an explicit total override the sum', () => {
    const b = budget({ limits: [...budget().limits, { ...budget().limits[0], id: 'l2', categoryID: null }] })
    expect(budgetReport(b, march, [])!.totalLimit).toBe(10000)
    expect(budgetReport(budget({ totalLimit: 50000 }), march, [tx({})])!.totalRemaining).toBe(49000)
  })

  it('shows a zero limit as over on any spend, with a zero fraction', () => {
    const b = budget({ limits: [{ ...budget().limits[0], limit: 0 }] })
    const line = budgetReport(b, march, [tx({ amount: 1 })])!.lines[0]
    expect([line.state, line.fraction]).toEqual(['over', 0])
  })

  it('knows which months a budget covers', () => {
    expect(budgetIsActive(budget(), { year: 2026, month: 12 })).toBe(false)
    expect(budgetIsActive(budget({ repeatsMonthly: false }), { year: 2027, month: 2 })).toBe(false)
    expect(budgetIsActive(budget({ endMonth: { year: 2027, month: 2 } }), march)).toBe(false)
    expect(budgetIsActive(budget({ isActive: false }), march)).toBe(false)
  })
})

describe('cash flow and insights', () => {
  const march = rangeFor('month', d(2027, 3, 1))

  it('summarises income, expenses and savings rate', () => {
    const s = cashflow([tx({ amount: 100000, kind: 'income' }), tx({ amount: 75000 })], march)
    expect(s).toEqual({ income: 100000, expenses: 75000, net: 25000, savingsRate: 0.25 })
    expect(cashflow([tx({})], march).savingsRate).toBeNull()
  })

  it('fills empty months between busy ones', () => {
    const range = { start: new Date(2027, 0, 1), end: new Date(2027, 3, 1) }
    const buckets = cashflowBuckets([tx({ date: d(2027, 1, 5) }), tx({ date: d(2027, 3, 5) })], range, 'month')
    expect(buckets.map((b) => b.summary.expenses)).toEqual([1000, 0, 1000])
  })

  it('sorts category slices by amount, then name', () => {
    const b = categoryBreakdown([
      tx({ amount: 300, categoryID: 'b', categoryName: 'B' }), tx({ amount: 300, categoryID: 'a', categoryName: 'A' }),
      tx({ amount: 900, categoryID: null }),
    ], 'expense', march)
    expect(b.slices.map((s) => s.categoryName)).toEqual(['Uncategorized', 'A', 'B'])
    expect(b.total).toBe(1500)
  })

  it('builds weeks from the chosen first weekday', () => {
    const wed = d(2027, 3, 10)
    expect(rangeFor('week', wed, 1).start).toEqual(new Date(2027, 2, 7))
    expect(rangeFor('week', wed, 2).start).toEqual(new Date(2027, 2, 8))
    expect(shifted(rangeFor('month', d(2027, 1, 31)), 1, 'month').start).toEqual(new Date(2027, 1, 1))
  })
})

describe('ledger list', () => {
  it('groups by day, newest first, with the day net', () => {
    const sections = groupByDay([tx({ date: d(2027, 3, 1) }), tx({ date: d(2027, 3, 2), kind: 'income', amount: 5000 }), tx({ date: d(2027, 3, 2, 9) })])
    expect(sections.map((s) => s.day.getDate())).toEqual([2, 1])
    expect(sections[0].net).toBe(4000)
    expect(sections[0].transactions[0].kind).toBe('income')
  })

  it('filters by text ignoring case and accents, with inclusive amount bounds', () => {
    const list = [tx({ payee: 'Café Rouge' }), tx({ note: 'groceries', amount: 2000 })]
    expect(applyFilter({ ...emptyCriteria, searchText: 'cafe' }, list)).toHaveLength(1)
    expect(applyFilter({ ...emptyCriteria, minAmount: 2000 }, list)).toHaveLength(1)
    expect(applyFilter({ ...emptyCriteria, kinds: new Set(['income'] as const) }, list)).toHaveLength(0)
  })
})

describe('money', () => {
  it('formats with the sign the kind implies and never signs zero', () => {
    expect(formatAmount(1250, 'expense', 'USD', 'minusOnly', 'en-US')).toBe('-$12.50')
    expect(formatAmount(1250, 'income', 'USD', 'alwaysShowPlus', 'en-US')).toBe('+$12.50')
    expect(formatAmount(0, 'expense', 'USD', 'alwaysShowPlus', 'en-US')).toBe('$0.00')
  })

  it('parses typed amounts into cents', () => {
    expect(parseAmount('12')).toBe(1200)
    expect(parseAmount('1,234.5')).toBe(123450)
    expect(parseAmount('$0.07')).toBe(7)
    expect(parseAmount('-3')).toBeNull()
    expect(parseAmount('1.234')).toBeNull()
    expect(parseAmount('')).toBeNull()
  })
})
