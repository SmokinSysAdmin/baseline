import type { Category, Transaction } from './types'

// Envelopes: money set aside in each spending category, carried over from
// month to month. A balance is never stored; it is worked out from the
// envelope entries and the ledger, the same way on every device:
//
//   the latest starting amount
//   + money added or taken out since
//   - reconciled spending in the category dated after the start's day
//   + reconciled refunds in the category dated after that day

export interface EnvelopeEntry {
  id: string
  categoryID: string
  /** `start`: what is in the envelope today, typed in. `adjust`: added (+) or taken out (−). */
  kind: 'start' | 'adjust'
  amount: number
  /** For a start: the calendar day it counts from, `yyyy-MM-dd`. */
  asOf: string | null
  /** Shared by the two halves of a move between envelopes. */
  moveID: string | null
  note: string
  occurredAt: Date
}

export interface Envelope {
  category: Category
  /** Null until an amount has been set. */
  available: number | null
  asOf: string | null
  startAmount: number
  /** Net of money added and taken out since the start. */
  added: number
  spent: number
  refunded: number
  /** Entries since the start, newest first, for the envelope's history. */
  history: EnvelopeEntry[]
}

const pad = (n: number) => String(n).padStart(2, '0')

/** The calendar day where this browser is, as `yyyy-MM-dd`. */
export const localDay = (date: Date): string =>
  `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`

/** Whether a category is an envelope: spending categories in use, not the built-in fallback. */
export const isEnvelope = (c: Category): boolean => c.kind !== 'income' && !c.isSystem && !c.isArchived

export function envelopeFor(category: Category, entries: readonly EnvelopeEntry[], transactions: readonly Transaction[]): Envelope {
  const mine = entries
    .filter((e) => e.categoryID === category.id)
    // Ties (one save, or clocks that agree to the millisecond) are broken the
    // same way on every device: a start before an adjustment, then by id.
    .sort((a, b) => a.occurredAt.getTime() - b.occurredAt.getTime()
      || (a.kind === b.kind ? 0 : a.kind === 'start' ? -1 : 1)
      || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0))
  const startAt = mine.map((e) => e.kind).lastIndexOf('start')
  const empty: Envelope = { category, available: null, asOf: null, startAmount: 0, added: 0, spent: 0, refunded: 0, history: [] }
  if (startAt < 0) return empty

  const start = mine[startAt]
  const asOf = start.asOf as string
  const since = mine.slice(startAt + 1)
  const added = since.reduce((sum, e) => sum + e.amount, 0)
  let spent = 0
  let refunded = 0
  for (const t of transactions) {
    if (t.categoryID !== category.id || !t.isReconciled || localDay(t.date) <= asOf) continue
    if (t.kind === 'expense') spent += t.amount
    else if (t.kind === 'income') refunded += t.amount
  }
  return {
    category, asOf, startAmount: start.amount, added, spent, refunded,
    available: start.amount + added - spent + refunded,
    history: [start, ...since].reverse(),
  }
}

export interface EnvelopeList {
  envelopes: Envelope[]
  /** What there is to spend across every envelope that has an amount. */
  total: number
}

export function envelopeList(
  categories: readonly Category[], entries: readonly EnvelopeEntry[], transactions: readonly Transaction[],
): EnvelopeList {
  const envelopes = categories.filter(isEnvelope).map((c) => envelopeFor(c, entries, transactions))
  return { envelopes, total: envelopes.reduce((sum, e) => sum + (e.available ?? 0), 0) }
}

/**
 * Zero-based budgeting: money not yet given a job, net worth minus what is
 * set aside in envelopes. An overspent envelope counts as nothing set aside,
 * not as a negative, so the overspending has to be covered from here.
 */
export const leftToAssign = (netWorth: number, envelopes: readonly Envelope[]): number =>
  netWorth - envelopes.reduce((sum, e) => sum + Math.max(e.available ?? 0, 0), 0)
