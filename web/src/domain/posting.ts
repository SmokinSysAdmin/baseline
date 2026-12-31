import { dueOccurrences, nextDueDate, occurrenceKey, postedOccurrenceID } from './recurrence'
import type { Account, Category, RecurringRule } from './types'

// Port of RecurringService.postDueOccurrences: what to insert and how far to
// advance each rule. Pure, so it can be tested; data/mutations.ts runs it.

export const DEFAULT_BACKFILL_LIMIT = 24

export interface PostedRow {
  id: string
  household_id: string
  amount_minor_units: number
  kind: string
  date: string
  note: string
  payee: string
  currency_code: string
  origin_rule_id: string
  occurrence_key: string
  account_id: string | null
  category_id: string | null
}

export interface RuleAdvance {
  id: string
  occurrence_index: number
  /** null when the rule has no further occurrence (ended); leave the stored date alone. */
  next_due_date: string | null
}

export interface PostingPlan {
  rows: PostedRow[]
  advances: RuleAdvance[]
}

export function planPostings(args: {
  householdID: string
  rules: readonly RecurringRule[]
  accounts: readonly Account[]
  categories: readonly Category[]
  /** Occurrence keys already in the ledger, posted here or on a phone. */
  postedKeys: ReadonlySet<string>
  asOf: Date
  limit?: number
  /** Only these rules (for "post now"); otherwise every active auto-posting rule. */
  onlyRuleID?: string
}): PostingPlan {
  const limit = args.limit ?? DEFAULT_BACKFILL_LIMIT
  const accounts = new Map(args.accounts.map((a) => [a.id, a]))
  const categories = new Set(args.categories.map((c) => c.id))
  const candidates = args.onlyRuleID
    ? args.rules.filter((r) => r.id === args.onlyRuleID)
    : args.rules.filter((r) => r.isActive && r.autoPost).sort((a, b) => a.nextDueDate.getTime() - b.nextDueDate.getTime())

  const rows: PostedRow[] = []
  const advances: RuleAdvance[] = []
  for (const rule of candidates) {
    const remaining = limit - rows.length
    if (remaining <= 0) break
    const due = dueOccurrences(rule, args.asOf, args.onlyRuleID ? 1 : remaining)
    const last = due.at(-1)
    if (!last) continue
    // A rule whose account or category has since been deleted posts without it.
    const account = rule.accountID ? accounts.get(rule.accountID) : undefined
    for (const occurrence of due) {
      const key = occurrenceKey(occurrence)
      if (args.postedKeys.has(key)) continue
      rows.push({
        id: postedOccurrenceID(args.householdID, key),
        household_id: args.householdID,
        amount_minor_units: rule.amount,
        kind: rule.kind,
        date: occurrence.date.toISOString(),
        note: rule.note,
        payee: rule.name,
        currency_code: account?.currencyCode ?? 'USD',
        origin_rule_id: rule.id,
        occurrence_key: key,
        account_id: account ? account.id : null,
        category_id: rule.categoryID && categories.has(rule.categoryID) ? rule.categoryID : null,
      })
    }
    // Advance past everything examined, including occurrences a phone posted.
    const index = Math.max(rule.occurrenceIndex, last.index + 1)
    const next = nextDueDate({ ...rule, occurrenceIndex: index })
    advances.push({ id: rule.id, occurrence_index: index, next_due_date: next ? next.toISOString() : null })
  }
  return { rows, advances }
}
