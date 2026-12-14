import { describe, expect, it } from 'vitest'
import { planPostings } from './posting'
import { occurrenceKey, postedOccurrenceID } from './recurrence'
import type { Account, Category, RecurringRule } from './types'

const household = '1b6a0e8e-2f0d-4c0a-9a7e-2d7f3c1b9e11'
const account: Account = { id: 'acc', name: 'Card', kind: 'card', openingBalance: 0, currencyCode: 'CAD', symbolName: 'x', colorHex: '#000000', sortIndex: 0, isArchived: false }
const category: Category = { id: 'cat', name: 'Rent', kind: 'expense', symbolName: 'x', colorHex: '#000000', isSystem: false, sortIndex: 0, isArchived: false }
const rule = (over: Partial<RecurringRule> = {}): RecurringRule => ({
  id: '0a0b0c0d-1111-2222-3333-444455556666', name: 'Rent', amount: 120000, kind: 'expense', cadence: 'monthly',
  anchorDate: new Date(2027, 0, 1, 9), occurrenceIndex: 0, nextDueDate: new Date(2027, 0, 1, 9), endDate: null,
  isActive: true, autoPost: true, note: 'flat', accountID: 'acc', categoryID: 'cat', ...over,
})
const plan = (over: Partial<Parameters<typeof planPostings>[0]> = {}) => planPostings({
  householdID: household, rules: [rule()], accounts: [account], categories: [category],
  postedKeys: new Set(), asOf: new Date(2027, 2, 15), ...over,
})

describe('planPostings', () => {
  it('posts each due occurrence with the derived id, payee, account currency and category', () => {
    const { rows, advances } = plan()
    expect(rows).toHaveLength(3)
    const key = occurrenceKey({ ruleID: rule().id, index: 2 })
    expect(rows[2]).toMatchObject({
      id: postedOccurrenceID(household, key), occurrence_key: key, payee: 'Rent', note: 'flat',
      currency_code: 'CAD', account_id: 'acc', category_id: 'cat', origin_rule_id: rule().id,
    })
    expect(advances).toEqual([{ id: rule().id, occurrence_index: 3, next_due_date: new Date(2027, 3, 1, 9).toISOString() }])
  })

  it('skips occurrences a phone already posted but still advances past them', () => {
    const posted = new Set([occurrenceKey({ ruleID: rule().id, index: 0 }), occurrenceKey({ ruleID: rule().id, index: 1 })])
    const { rows, advances } = plan({ postedKeys: posted })
    expect(rows.map((r) => r.occurrence_key)).toEqual([occurrenceKey({ ruleID: rule().id, index: 2 })])
    expect(advances[0].occurrence_index).toBe(3)
  })

  it('posts without an account or category that no longer exists', () => {
    const { rows } = plan({ accounts: [], categories: [] })
    expect(rows[0]).toMatchObject({ account_id: null, category_id: null, currency_code: 'USD' })
  })

  it('ignores inactive and manual rules and respects the limit', () => {
    expect(plan({ rules: [rule({ isActive: false }), rule({ autoPost: false })] }).rows).toEqual([])
    expect(plan({ limit: 2 }).rows).toHaveLength(2)
  })

  it('posts one occurrence of a manual rule on request', () => {
    const { rows } = plan({ rules: [rule({ autoPost: false })], onlyRuleID: rule().id })
    expect(rows).toHaveLength(1)
  })

  it('leaves the stored due date alone once a rule has ended', () => {
    const { advances } = plan({ rules: [rule({ endDate: new Date(2027, 1, 1, 9) })] })
    expect(advances[0]).toMatchObject({ occurrence_index: 2, next_due_date: null })
  })
})
