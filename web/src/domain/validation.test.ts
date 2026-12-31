import { describe, expect, it } from 'vitest'
import { nameErrors, validateAccount, validateBudget, validateRecurring, validateTransaction } from './validation'
import type { Category } from './types'

const now = new Date(2027, 2, 10, 12)
const draft = { amount: 100, kind: 'expense' as const, date: now, note: '', payee: '', accountID: 'a', categoryID: 'c' }
const income: Category = { id: 'c', name: 'Pay', kind: 'income', symbolName: 'x', colorHex: '#000000', isSystem: false, sortIndex: 0, isArchived: false }

describe('validation, as on the phone', () => {
  it('requires a name of at most 60 characters, counting emoji as one', () => {
    expect(nameErrors('  ')).toEqual(['emptyName'])
    expect(nameErrors('a'.repeat(60))).toEqual([])
    expect(nameErrors('a'.repeat(61))).toEqual(['nameTooLong'])
    expect(nameErrors('👨‍👩‍👧'.repeat(60))).toEqual([])
  })

  it('checks entries for amount, account, category, kind and date range', () => {
    expect(validateTransaction(draft, undefined, now)).toEqual([])
    expect(validateTransaction({ ...draft, amount: 0, accountID: null, categoryID: null }, undefined, now))
      .toEqual(['nonPositiveAmount', 'missingAccount', 'missingCategory'])
    expect(validateTransaction(draft, income, now)).toEqual(['categoryKindMismatch'])
    // Money in may go to a spending category, as a refund.
    expect(validateTransaction({ ...draft, kind: 'income' }, { ...income, kind: 'expense' }, now)).toEqual([])
    expect(validateTransaction({ ...draft, date: new Date(2028, 2, 11) }, undefined, now)).toEqual(['dateTooFarInFuture'])
    expect(validateTransaction({ ...draft, date: new Date(1977, 2, 9) }, undefined, now)).toEqual(['dateTooFarInPast'])
  })

  it('checks accounts, budgets and recurring items', () => {
    expect(validateAccount({ name: 'Cash', kind: 'cash', openingBalance: -500, currencyCode: 'usd', symbolName: '', colorHex: 'teal', sortIndex: 0 }))
      .toEqual(['invalidCurrencyCode', 'emptySymbolName', 'invalidColorHex'])
    const budget = { name: 'B', startMonth: { year: 2027, month: 3 }, endMonth: { year: 2027, month: 2 }, repeatsMonthly: true, totalLimit: null, colorHex: '#0F5257', limits: [{ categoryID: 'c', limit: 1 }, { categoryID: 'c', limit: -1 }] }
    expect(validateBudget(budget)).toEqual(['budgetEndBeforeStart', 'duplicateBudgetLimitCategory', 'negativeLimit'])
    expect(validateBudget({ ...budget, endMonth: null, limits: [] })).toEqual(['noBudgetLimits'])
    expect(validateRecurring({ name: 'Rent', amount: 1, kind: 'expense', cadence: 'monthly', anchorDate: now, endDate: new Date(2027, 2, 9), autoPost: false, note: '', accountID: null, categoryID: null }))
      .toEqual(['recurringEndBeforeAnchor'])
  })
})
