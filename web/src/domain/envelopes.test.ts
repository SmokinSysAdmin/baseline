import { describe, expect, it } from 'vitest'
import type { Category, Transaction } from './types'
import { envelopeFor, envelopeList, leftToAssign, localDay, type EnvelopeEntry } from './envelopes'

const category = (id: string, kind: Category['kind'] = 'expense', extra: Partial<Category> = {}): Category => ({
  id, name: id, kind, symbolName: 'tag.fill', colorHex: '#0F5257', sortIndex: 0, isSystem: false, isArchived: false, ...extra,
})
const groceries = category('groceries')

// Local noon, as imported lines are stored, so the day is the same in every time zone.
const on = (day: string) => new Date(`${day}T12:00:00`)

let n = 0
const tx = (day: string, amount: number, extra: Partial<Transaction> = {}): Transaction => ({
  id: `t${n++}`, amount, kind: 'expense', date: on(day), note: '', payee: '', accountID: 'a', accountName: 'A',
  categoryID: 'groceries', categoryName: 'Groceries', categorySymbolName: '', categoryColorHex: '', currencyCode: 'CAD',
  originRuleID: null, isReconciled: true, importFingerprint: null, transferPeerID: null, ...extra,
})
const start = (amount: number, asOf: string, at = `${asOf}T15:00:00`): EnvelopeEntry => ({
  id: `e${n++}`, categoryID: 'groceries', kind: 'start', amount, asOf, moveID: null, note: '', occurredAt: new Date(at),
})
const adjust = (amount: number, at: string, moveID: string | null = null): EnvelopeEntry => ({
  id: `e${n++}`, categoryID: 'groceries', kind: 'adjust', amount, asOf: null, moveID, note: '', occurredAt: new Date(at),
})

describe('an envelope', () => {
  it('has no balance until an amount is set', () => {
    expect(envelopeFor(groceries, [], [tx('2026-12-20', 1000)]).available).toBeNull()
  })

  it('starts at the amount typed in, and only spending after that day comes out', () => {
    const env = envelopeFor(groceries, [start(45000, '2026-12-15')], [
      tx('2026-12-15', 9999), // the same day: already accounted for
      tx('2026-12-16', 4250),
      tx('2026-12-20', 1000),
    ])
    expect(env).toMatchObject({ available: 39750, spent: 5250, asOf: '2026-12-15' })
  })

  it('ignores lines not yet reconciled', () => {
    const env = envelopeFor(groceries, [start(10000, '2026-12-15')], [tx('2026-12-16', 4000, { isReconciled: false })])
    expect(env.available).toBe(10000)
  })

  it('takes refunds back in, and ignores other categories and transfers', () => {
    const env = envelopeFor(groceries, [start(10000, '2026-12-15')], [
      tx('2026-12-16', 3000),
      tx('2026-12-17', 1200, { kind: 'income' }),
      tx('2026-12-17', 5000, { categoryID: 'fun' }),
      tx('2026-12-18', 7000, { kind: 'transfer_out', categoryID: null }),
    ])
    expect(env).toMatchObject({ available: 8200, spent: 3000, refunded: 1200 })
  })

  it('adds and takes out money, and goes negative when overspent', () => {
    const env = envelopeFor(groceries,
      [start(5000, '2026-12-15'), adjust(2000, '2026-12-16T09:00:00'), adjust(-1000, '2026-12-17T09:00:00')],
      [tx('2026-12-18', 9000)])
    expect(env).toMatchObject({ available: -3000, added: 1000 })
  })

  it('starts again from a new amount typed in later, dropping what came before', () => {
    const env = envelopeFor(groceries,
      [start(5000, '2026-12-15'), adjust(2000, '2026-12-16T09:00:00'), start(30000, '2026-12-20')],
      [tx('2026-12-18', 1000), tx('2026-12-21', 500)])
    expect(env).toMatchObject({ available: 29500, asOf: '2026-12-20', added: 0, spent: 500 })
  })

  it('carries over from month to month', () => {
    const env = envelopeFor(groceries, [start(10000, '2026-11-30')], [tx('2026-12-01', 2000), tx('2027-01-03', 3000)])
    expect(env.available).toBe(5000)
  })
})

describe('the envelope list', () => {
  it('holds spending categories, not income, Uncategorized or archived ones', () => {
    const list = envelopeList([
      groceries, category('pay', 'income'), category('gifts', 'both'),
      category('uncategorized', 'both', { isSystem: true }), category('old', 'expense', { isArchived: true }),
    ], [start(1000, '2026-12-15')], [])
    expect(list.envelopes.map((e) => e.category.id)).toEqual(['groceries', 'gifts'])
    expect(list.total).toBe(1000)
  })
})

it('localDay is the calendar day where the browser is', () => {
  expect(localDay(new Date(2026, 11, 31, 23, 59))).toBe('2026-12-31')
  expect(localDay(new Date(2027, 0, 1, 0, 1))).toBe('2027-01-01')
})

it('reads an overspent amount typed with a minus', async () => {
  const { parseSignedAmount } = await import('./money')
  expect(parseSignedAmount('-25')).toBe(-2500)
  expect(parseSignedAmount('755')).toBe(75500)
  expect(parseSignedAmount('abc')).toBeNull()
})

it('orders entries saved at the same moment the same way everywhere: the start first', () => {
  const at = '2026-12-15T15:00:00'
  const env = envelopeFor(groceries, [adjust(500, at), start(1000, '2026-12-15', at)], [])
  expect(env.available).toBe(1500)
})

describe('money left to put in envelopes', () => {
  const fun = category('fun')
  const gifts = category('gifts')

  it('is net worth minus what is set aside', () => {
    const list = envelopeList([groceries, fun], [start(1_132_500, '2026-12-01'), { ...start(23, '2026-12-01'), id: 'f', categoryID: 'fun' }], [])
    expect(leftToAssign(1_132_525, list.envelopes)).toBe(2)
  })

  it('counts an overspent envelope as nothing set aside, and one with no amount yet as nothing', () => {
    const list = envelopeList([groceries, fun, gifts],
      [start(50_000, '2026-12-01'), { ...start(-4_000, '2026-12-01'), id: 'f', categoryID: 'fun' }], [])
    expect(leftToAssign(60_000, list.envelopes)).toBe(10_000)
  })

  it('is negative when more is set aside than there is', () => {
    const list = envelopeList([groceries], [start(50_000, '2026-12-01')], [])
    expect(leftToAssign(40_000, list.envelopes)).toBe(-10_000)
  })
})
