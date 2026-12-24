import { useCallback } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { supabase } from '../lib/supabase'
import type { Account, Budget, Category, RecurringRule, Transaction } from '../domain/types'
import type { EnvelopeEntry } from '../domain/envelopes'
import {
  ACCOUNT_COLUMNS, BUDGET_COLUMNS, CATEGORY_COLUMNS, ENVELOPE_COLUMNS, LIMIT_COLUMNS, RULE_COLUMNS, TRANSACTION_COLUMNS,
  toAccount, toBudgets, toCategory, toEnvelopeEntry, toRule, toTransaction,
  type AccountRow, type BudgetRow, type CategoryRow, type EnvelopeRow, type LimitRow, type RuleRow, type TransactionRow,
} from './rows'

// The whole household ledger, read straight from Supabase. A family ledger
// is small enough to hold in memory, which is what the phones do too, and
// every figure is then computed from it with the same logic as the app.

export interface Ledger {
  accounts: Account[]
  categories: Category[]
  transactions: Transaction[]
  rules: RecurringRule[]
  budgets: Budget[]
  envelopeEntries: EnvelopeEntry[]
  /** Occurrence keys of recurring postings already in the ledger. */
  postedKeys: Set<string>
}

const PAGE = 1000

/** Every row of a household's table, a page at a time (PostgREST caps responses). */
async function fetchAll<T>(table: string, columns: string, householdID: string): Promise<T[]> {
  const rows: T[] = []
  for (let from = 0; ; from += PAGE) {
    const { data, error } = await supabase
      .from(table)
      .select(columns)
      .eq('household_id', householdID)
      .order('id')
      .range(from, from + PAGE - 1)
    if (error) throw error
    rows.push(...(data as unknown as T[]))
    if (!data || data.length < PAGE) return rows
  }
}

const byOrderThenName = <T extends { sortIndex: number; name: string }>(a: T, b: T) =>
  a.sortIndex - b.sortIndex || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0)

export async function fetchLedger(householdID: string): Promise<Ledger> {
  const [accountRows, categoryRows, transactionRows, ruleRows, budgetRows, limitRows, envelopeRows] = await Promise.all([
    fetchAll<AccountRow>('accounts', ACCOUNT_COLUMNS, householdID),
    fetchAll<CategoryRow>('categories', CATEGORY_COLUMNS, householdID),
    fetchAll<TransactionRow>('transactions', TRANSACTION_COLUMNS, householdID),
    fetchAll<RuleRow>('recurring_rules', RULE_COLUMNS, householdID),
    fetchAll<BudgetRow>('budgets', BUDGET_COLUMNS, householdID),
    fetchAll<LimitRow>('budget_limits', LIMIT_COLUMNS, householdID),
    fetchAll<EnvelopeRow>('envelope_entries', ENVELOPE_COLUMNS, householdID),
  ])
  const accounts = accountRows.map(toAccount).sort(byOrderThenName)
  const categories = categoryRows.map(toCategory).sort(byOrderThenName)
  const accountMap = new Map(accounts.map((a) => [a.id, a]))
  const categoryMap = new Map(categories.map((c) => [c.id, c]))
  const transactions = transactionRows
    .map((r) => toTransaction(r, accountMap, categoryMap))
    .sort((a, b) => b.date.getTime() - a.date.getTime() || (a.id.toUpperCase() < b.id.toUpperCase() ? 1 : -1))
  const rules = ruleRows.map(toRule).sort((a, b) => a.nextDueDate.getTime() - b.nextDueDate.getTime())
  const postedKeys = new Set(transactionRows.map((r) => r.occurrence_key).filter(Boolean))
  return { accounts, categories, transactions, rules, budgets: toBudgets(budgetRows, limitRows, categoryMap),
    envelopeEntries: envelopeRows.map(toEnvelopeEntry), postedKeys }
}

export const ledgerKey = (householdID: string) => ['ledger', householdID] as const

/**
 * The ledger, refreshed when the tab regains focus and every 30 seconds, so
 * entries made on a phone show up without a reload.
 */
export function useLedger(householdID: string) {
  return useQuery({
    queryKey: ledgerKey(householdID),
    queryFn: () => fetchLedger(householdID),
    refetchOnWindowFocus: true,
    refetchInterval: 30_000,
  })
}

export function useRefreshLedger(householdID: string) {
  const client = useQueryClient()
  return useCallback(() => client.invalidateQueries({ queryKey: ledgerKey(householdID) }), [client, householdID])
}
