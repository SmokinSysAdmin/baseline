import { contains, startOfDay } from './calendar'
import { sum } from './money'
import type { DateRange, Transaction, TransactionKind } from './types'
import { signedAmount } from './types'

// Ports of TransactionGrouper and TransactionFilter.

export interface DaySection {
  day: Date
  transactions: Transaction[]
  /** Income minus expenses for the day. */
  net: number
}

/** Newest day first; within a day newest first, ties broken by id as on the phone. */
export function groupByDay(transactions: readonly Transaction[]): DaySection[] {
  const days = new Map<number, Transaction[]>()
  for (const t of transactions) {
    const key = startOfDay(t.date).getTime()
    days.set(key, [...(days.get(key) ?? []), t])
  }
  return [...days]
    .map(([key, list]) => {
      const sorted = [...list].sort((a, b) =>
        b.date.getTime() - a.date.getTime() || (a.id.toUpperCase() < b.id.toUpperCase() ? 1 : -1))
      return { day: new Date(key), transactions: sorted, net: sum(sorted.map(signedAmount)) }
    })
    .sort((a, b) => b.day.getTime() - a.day.getTime())
}

export interface FilterCriteria {
  accountIDs: ReadonlySet<string>
  categoryIDs: ReadonlySet<string>
  kinds: ReadonlySet<TransactionKind>
  minAmount: number | null
  maxAmount: number | null
  dateRange: DateRange | null
  searchText: string
}

export const emptyCriteria: FilterCriteria = {
  accountIDs: new Set(),
  categoryIDs: new Set(),
  kinds: new Set(),
  minAmount: null,
  maxAmount: null,
  dateRange: null,
  searchText: '',
}

export const isEmptyCriteria = (c: FilterCriteria): boolean =>
  c.accountIDs.size === 0 && c.categoryIDs.size === 0 && c.kinds.size === 0
  && c.minAmount === null && c.maxAmount === null && c.dateRange === null && c.searchText === ''

/** Case- and accent-insensitive, like the phone's search. */
const fold = (text: string): string => text.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase()

export function applyFilter(c: FilterCriteria, transactions: readonly Transaction[]): Transaction[] {
  if (isEmptyCriteria(c)) return [...transactions]
  const query = fold(c.searchText)
  return transactions.filter((t) => {
    if (c.accountIDs.size && !(t.accountID && c.accountIDs.has(t.accountID))) return false
    if (c.categoryIDs.size && !(t.categoryID && c.categoryIDs.has(t.categoryID))) return false
    if (c.kinds.size && !c.kinds.has(t.kind)) return false
    // Both bounds are inclusive.
    if (c.minAmount !== null && t.amount < c.minAmount) return false
    if (c.maxAmount !== null && t.amount > c.maxAmount) return false
    if (c.dateRange && !contains(c.dateRange, t.date)) return false
    if (query && !fold(t.note).includes(query) && !fold(t.payee).includes(query)) return false
    return true
  })
}
