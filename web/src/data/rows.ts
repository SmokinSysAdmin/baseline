import type { EnvelopeEntry } from '../domain/envelopes'
import type { Account, Budget, BudgetLimit, Category, RecurringRule, Transaction } from '../domain/types'
import { isTransfer, TRANSACTION_KINDS, TRANSFER_LABEL, UNASSIGNED_ACCOUNT_NAME, UNCATEGORIZED } from '../domain/types'
import { nextDueDate } from '../domain/recurrence'

// Database rows as PostgREST returns them, and the mapping to the screens'
// shapes. Mirrors Baseline/Sync/LedgerQueries.swift.

export interface AccountRow {
  id: string; name: string; kind: string; opening_balance_minor_units: number; currency_code: string
  symbol_name: string; color_hex: string; sort_index: number; is_archived: boolean
}
export interface CategoryRow {
  id: string; name: string; kind: string; symbol_name: string; color_hex: string
  is_system: boolean; sort_index: number; is_archived: boolean
}
export interface TransactionRow {
  id: string; amount_minor_units: number; kind: string; date: string; note: string; payee: string
  currency_code: string; origin_rule_id: string | null; account_id: string | null; category_id: string | null
  occurrence_key: string
  is_reconciled: boolean; import_fingerprint: string | null; transfer_peer_id: string | null
}
export interface RuleRow {
  id: string; name: string; amount_minor_units: number; kind: string; cadence: string; anchor_date: string
  occurrence_index: number; next_due_date: string; end_date: string | null; is_active: boolean; auto_post: boolean
  note: string; account_id: string | null; category_id: string | null
}
export interface BudgetRow {
  id: string; name: string; start_year: number; start_month: number; end_year: number | null; end_month: number | null
  repeats_monthly: boolean; total_limit_minor_units: number | null; color_hex: string; is_active: boolean; created_at: string
}
export interface LimitRow {
  id: string; budget_id: string; category_id: string | null; limit_minor_units: number; sort_index: number
}

export const ACCOUNT_COLUMNS = 'id,name,kind,opening_balance_minor_units,currency_code,symbol_name,color_hex,sort_index,is_archived'
export const CATEGORY_COLUMNS = 'id,name,kind,symbol_name,color_hex,is_system,sort_index,is_archived'
export const TRANSACTION_COLUMNS = 'id,amount_minor_units,kind,date,note,payee,currency_code,origin_rule_id,account_id,category_id,occurrence_key,is_reconciled,import_fingerprint,transfer_peer_id'
export const ENVELOPE_COLUMNS = 'id,category_id,kind,amount_minor_units,as_of,move_id,note,occurred_at'
export interface EnvelopeRow {
  id: string; category_id: string; kind: string; amount_minor_units: number; as_of: string | null
  move_id: string | null; note: string | null; occurred_at: string
}
export const toEnvelopeEntry = (r: EnvelopeRow): EnvelopeEntry => ({
  id: r.id, categoryID: r.category_id, kind: r.kind === 'start' ? 'start' : 'adjust', amount: Number(r.amount_minor_units),
  asOf: r.as_of, moveID: r.move_id, note: r.note ?? '', occurredAt: new Date(r.occurred_at),
})
export const RULE_COLUMNS = 'id,name,amount_minor_units,kind,cadence,anchor_date,occurrence_index,next_due_date,end_date,is_active,auto_post,note,account_id,category_id'
export const BUDGET_COLUMNS = 'id,name,start_year,start_month,end_year,end_month,repeats_monthly,total_limit_minor_units,color_hex,is_active,created_at'
export const LIMIT_COLUMNS = 'id,budget_id,category_id,limit_minor_units,sort_index'

const oneOf = <T extends string>(value: string, allowed: readonly T[], fallback: T): T =>
  (allowed as readonly string[]).includes(value) ? (value as T) : fallback

export const toAccount = (r: AccountRow): Account => ({
  id: r.id, name: r.name, kind: oneOf(r.kind, ['cash', 'card'], 'cash'),
  openingBalance: Number(r.opening_balance_minor_units), currencyCode: r.currency_code,
  symbolName: r.symbol_name, colorHex: r.color_hex, sortIndex: r.sort_index, isArchived: r.is_archived,
})

export const toCategory = (r: CategoryRow): Category => ({
  id: r.id, name: r.name, kind: oneOf(r.kind, ['expense', 'income', 'both'], 'expense'),
  symbolName: r.symbol_name, colorHex: r.color_hex, isSystem: r.is_system, sortIndex: r.sort_index, isArchived: r.is_archived,
})

export function toTransaction(r: TransactionRow, accounts: Map<string, Account>, categories: Map<string, Category>): Transaction {
  const account = r.account_id ? accounts.get(r.account_id) : undefined
  const category = r.category_id ? categories.get(r.category_id) : undefined
  const kind = oneOf(r.kind, TRANSACTION_KINDS, 'expense')
  const label = isTransfer(kind) ? TRANSFER_LABEL : UNCATEGORIZED
  return {
    id: r.id, amount: Number(r.amount_minor_units), kind,
    date: new Date(r.date), note: r.note, payee: r.payee,
    accountID: r.account_id, accountName: account?.name ?? UNASSIGNED_ACCOUNT_NAME,
    categoryID: r.category_id, categoryName: category?.name ?? label.name,
    categorySymbolName: category?.symbolName ?? label.symbolName,
    categoryColorHex: category?.colorHex ?? label.colorHex,
    currencyCode: r.currency_code, originRuleID: r.origin_rule_id,
    isReconciled: r.is_reconciled ?? true, importFingerprint: r.import_fingerprint ?? null,
    transferPeerID: r.transfer_peer_id ?? null,
  }
}

/**
 * The next due date is worked out from the start date and how many
 * occurrences have passed, as the phones do (RecurringListViewModel). The
 * stored next_due_date is only a cache, and one written by an older build or
 * the one-time import can be out of date; it is used only for a paused or
 * ended rule, which has no next date.
 */
export const toRule = (r: RuleRow): RecurringRule => {
  const rule = {
    id: r.id, name: r.name, amount: Number(r.amount_minor_units), kind: oneOf(r.kind, ['expense', 'income'], 'expense'),
    cadence: oneOf(r.cadence, ['weekly', 'biweekly', 'monthly', 'yearly'], 'monthly'),
    anchorDate: new Date(r.anchor_date), occurrenceIndex: r.occurrence_index, nextDueDate: new Date(r.next_due_date),
    endDate: r.end_date ? new Date(r.end_date) : null, isActive: r.is_active, autoPost: r.auto_post, note: r.note,
    accountID: r.account_id, categoryID: r.category_id,
  } satisfies RecurringRule
  return { ...rule, nextDueDate: nextDueDate(rule) ?? rule.nextDueDate }
}

/** Budgets newest first, each with its limits in their saved order. */
export function toBudgets(budgets: BudgetRow[], limits: LimitRow[], categories: Map<string, Category>): Budget[] {
  const byBudget = new Map<string, BudgetLimit[]>()
  for (const l of limits) {
    const category = l.category_id ? categories.get(l.category_id) : undefined
    const limit: BudgetLimit = {
      id: l.id, limit: Number(l.limit_minor_units), categoryID: l.category_id,
      categoryName: category?.name ?? UNCATEGORIZED.name,
      categorySymbolName: category?.symbolName ?? UNCATEGORIZED.symbolName,
      categoryColorHex: category?.colorHex ?? UNCATEGORIZED.colorHex,
      sortIndex: l.sort_index,
    }
    byBudget.set(l.budget_id, [...(byBudget.get(l.budget_id) ?? []), limit])
  }
  return [...budgets]
    .sort((a, b) => new Date(b.created_at).getTime() - new Date(a.created_at).getTime())
    .map((b) => ({
      id: b.id, name: b.name,
      startMonth: { year: b.start_year, month: b.start_month },
      endMonth: b.end_year !== null && b.end_month !== null ? { year: b.end_year, month: b.end_month } : null,
      repeatsMonthly: b.repeats_monthly,
      totalLimit: b.total_limit_minor_units === null ? null : Number(b.total_limit_minor_units),
      colorHex: b.color_hex, isActive: b.is_active,
      limits: (byBudget.get(b.id) ?? []).sort((x, y) => x.sortIndex - y.sortIndex),
    }))
}
