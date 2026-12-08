import { v5 as uuidv5 } from 'uuid'
import { addDays, addMonths, addYears } from './calendar'
import type { Cadence, RecurringRule } from './types'

// Port of RecurrenceScheduler.swift. Every occurrence is computed from the
// anchor, never from the previous occurrence, so a rule anchored on the 31st
// lands on the 31st again after a short month.

export interface Occurrence {
  ruleID: string
  index: number
  date: Date
}

export function dateForIndex(index: number, anchor: Date, cadence: Cadence): Date {
  switch (cadence) {
    case 'weekly': return addDays(anchor, index * 7)
    case 'biweekly': return addDays(anchor, index * 14)
    case 'monthly': return addMonths(anchor, index)
    case 'yearly': return addYears(anchor, index)
  }
}

type Schedulable = Pick<RecurringRule, 'id' | 'anchorDate' | 'cadence' | 'occurrenceIndex' | 'endDate' | 'isActive'>

export function dueOccurrences(rule: Schedulable, asOf: Date, limit: number): Occurrence[] {
  if (!rule.isActive || limit <= 0) return []
  const results: Occurrence[] = []
  for (let index = rule.occurrenceIndex; results.length < limit; index++) {
    const date = dateForIndex(index, rule.anchorDate, rule.cadence)
    if (rule.endDate && date > rule.endDate) break
    if (date > asOf) break
    results.push({ ruleID: rule.id, index, date })
  }
  return results
}

export function nextDueDate(rule: Schedulable): Date | null {
  if (!rule.isActive) return null
  const date = dateForIndex(rule.occurrenceIndex, rule.anchorDate, rule.cadence)
  if (rule.endDate && date > rule.endDate) return null
  return date
}

/**
 * The key that makes an occurrence unique in the household. Swift's
 * `UUID.uuidString` is upper case, and the phones write it that way, so the
 * web must too or the same bill would be posted twice.
 */
export const occurrenceKey = (o: Pick<Occurrence, 'ruleID' | 'index'>): string =>
  `${o.ruleID.toUpperCase()}#${o.index}`

/** Fixed for the app; LedgerIDs.namespace in LedgerWriter.swift. */
const POSTED_OCCURRENCE_NAMESPACE = '6c1b2d84-3e0f-4a57-9b21-5f8e7a0c9d13'

/**
 * The id of the entry that posts one occurrence, identical to
 * `LedgerIDs.postedOccurrence` on the phone: UUIDv5 of
 * "<household, lower case>|<occurrence key>".
 */
export const postedOccurrenceID = (householdID: string, key: string): string =>
  uuidv5(`${householdID.toLowerCase()}|${key}`, POSTED_OCCURRENCE_NAMESPACE)
