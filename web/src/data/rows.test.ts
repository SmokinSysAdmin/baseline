import { describe, expect, it } from 'vitest'
import { toRule, type RuleRow } from './rows'

// Midnight on Dec 1 wherever the tests run, as a phone in that zone saves it.
const anchor = new Date(2026, 11, 1)

const row = (over: Partial<RuleRow>): RuleRow => ({
  id: '0b0c3a59-3f5c-4d0f-9e43-0a1d2f6e7b11', name: 'Rent', amount_minor_units: 75500, kind: 'expense',
  cadence: 'biweekly', anchor_date: anchor.toISOString(), occurrence_index: 1,
  next_due_date: new Date(2026, 11, 14).toISOString(), end_date: null, is_active: true, auto_post: false,
  note: '', account_id: null, category_id: null, ...over,
})

describe('toRule', () => {
  it('works out the next due date like the phones rather than trusting the stored one', () => {
    expect(toRule(row({})).nextDueDate).toEqual(new Date(2026, 11, 15))
  })

  it('keeps the stored date for a paused rule, which has no next date', () => {
    expect(toRule(row({ is_active: false })).nextDueDate).toEqual(new Date(2026, 11, 14))
  })
})
