import { describe, expect, it } from 'vitest'
import { dateForIndex, dueOccurrences, nextDueDate, occurrenceKey, postedOccurrenceID } from './recurrence'

// Mirrors RecurrenceSchedulerTests and RecurrenceMonthEndTests on the phone.
// Run with TZ=UTC (and again with TZ=America/Chicago; see package.json).

const d = (y: number, m: number, day: number, h = 0) => new Date(y, m - 1, day, h)

const rule = (over: Partial<Parameters<typeof dueOccurrences>[0]> = {}) => ({
  id: '0a0b0c0d-1111-2222-3333-444455556666',
  anchorDate: d(2027, 1, 31),
  cadence: 'monthly' as const,
  occurrenceIndex: 0,
  endDate: null,
  isActive: true,
  ...over,
})

describe('dateForIndex', () => {
  it('returns the anchor itself at index 0 for every cadence', () => {
    for (const cadence of ['weekly', 'biweekly', 'monthly', 'yearly'] as const) {
      expect(dateForIndex(0, d(2027, 5, 15), cadence)).toEqual(d(2027, 5, 15))
    }
  })

  it('steps weekly, biweekly and yearly from the anchor', () => {
    expect(dateForIndex(1, d(2027, 5, 15), 'weekly')).toEqual(d(2027, 5, 22))
    expect(dateForIndex(1, d(2027, 5, 15), 'biweekly')).toEqual(d(2027, 5, 29))
    expect(dateForIndex(1, d(2027, 5, 15), 'yearly')).toEqual(d(2028, 5, 15))
  })

  it('clamps the 31st to short months without drifting', () => {
    expect(dateForIndex(1, d(2027, 1, 31), 'monthly')).toEqual(d(2027, 2, 28))
    expect(dateForIndex(2, d(2027, 1, 31), 'monthly')).toEqual(d(2027, 3, 31))
    expect(dateForIndex(1, d(2028, 1, 31), 'monthly')).toEqual(d(2028, 2, 29))
    expect(dateForIndex(1, d(2027, 1, 30), 'monthly')).toEqual(d(2027, 2, 28))
  })

  it('clamps a leap-day anchor yearly and recovers in the next leap year', () => {
    expect(dateForIndex(1, d(2028, 2, 29), 'yearly')).toEqual(d(2029, 2, 28))
    expect(dateForIndex(4, d(2028, 2, 29), 'yearly')).toEqual(d(2032, 2, 29))
  })

  it('keeps the wall-clock time across a DST change', () => {
    const next = dateForIndex(1, d(2027, 3, 10, 9), 'weekly')
    expect([next.getDate(), next.getHours()]).toEqual([17, 9])
  })

  it('computes negative indexes', () => {
    expect(dateForIndex(-1, d(2027, 3, 31), 'monthly')).toEqual(d(2027, 2, 28))
  })
})

describe('dueOccurrences', () => {
  it('is empty before the anchor and for inactive rules', () => {
    expect(dueOccurrences(rule(), d(2027, 1, 30), 10)).toEqual([])
    expect(dueOccurrences(rule({ isActive: false }), d(2028, 1, 1), 10)).toEqual([])
  })

  it('includes an occurrence exactly at asOf', () => {
    expect(dueOccurrences(rule(), d(2027, 1, 31), 10).map((o) => o.index)).toEqual([0])
  })

  it('starts from the stored index and is contiguous', () => {
    const due = dueOccurrences(rule({ occurrenceIndex: 2 }), d(2027, 6, 1), 10)
    expect(due.map((o) => o.index)).toEqual([2, 3, 4])
    expect(due[0].date).toEqual(d(2027, 3, 31))
  })

  it('is capped at the limit, earliest first', () => {
    expect(dueOccurrences(rule(), d(2040, 1, 1), 3).map((o) => o.index)).toEqual([0, 1, 2])
  })

  it('stops at the end date', () => {
    const due = dueOccurrences(rule({ endDate: d(2027, 3, 31) }), d(2028, 1, 1), 10)
    expect(due.map((o) => o.index)).toEqual([0, 1, 2])
  })
})

describe('nextDueDate', () => {
  it('is the date at the current index, or null when inactive or ended', () => {
    expect(nextDueDate(rule({ occurrenceIndex: 1 }))).toEqual(d(2027, 2, 28))
    expect(nextDueDate(rule({ isActive: false }))).toBeNull()
    expect(nextDueDate(rule({ occurrenceIndex: 5, endDate: d(2027, 3, 1) }))).toBeNull()
  })
})

describe('posted occurrence ids', () => {
  it('writes the rule id in upper case, as Swift does', () => {
    expect(occurrenceKey({ ruleID: '0a0b0c0d-1111-2222-3333-444455556666', index: 3 }))
      .toBe('0A0B0C0D-1111-2222-3333-444455556666#3')
  })

  it('derives the same UUIDv5 as the phone', () => {
    // Reference value computed independently with Python's uuid.uuid5.
    const key = '0A0B0C0D-1111-2222-3333-444455556666#3'
    expect(postedOccurrenceID('1B6A0E8E-2F0D-4C0A-9A7E-2D7F3C1B9E11', key))
      .toBe('56e0a689-e250-564e-ab82-1e127f7bf85c')
  })
})
