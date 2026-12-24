import { FunctionsHttpError, type PostgrestError } from '@supabase/supabase-js'
import { supabase } from '../lib/supabase'
import { planPostings } from '../domain/posting'
import { nextDueDate } from '../domain/recurrence'
import { localDay } from '../domain/envelopes'
import type { Account } from '../domain/types'
import { isTransfer } from '../domain/types'
import {
  MAX_AMOUNT, messagesFor, validateAccount, validateBudget, validateCategory, validateRecurring, validateTransaction,
  type AccountDraft, type BudgetDraft, type CategoryDraft, type RecurringDraft, type TransactionDraft,
} from '../domain/validation'
import type { Ledger } from './ledger'

// Every change the web makes, mirroring Baseline/Data/Services. Writes go
// straight to Supabase as the signed-in person, so row-level security
// applies exactly as it does to the phones' uploads. Each statement is
// scoped to the household as well, as on the phone.
//
// A change the phones make in one local transaction that touches several
// rows (setup, deleting an account or category, saving a budget) is one
// database function here, so it happens completely or not at all
// (supabase/migrations/20261211000000_atomic_web_writes.sql).

/** A message meant for the person using the page. */
export class UserFacingError extends Error {}

function fail(errors: string[]): never {
  throw new UserFacingError(errors.join(' '))
}

async function run<T>(request: PromiseLike<{ data: T; error: PostgrestError | null }>): Promise<T> {
  const { data, error } = await request
  if (error) throw error
  return data
}

/** Turns any failure into words for the page. */
export function describeError(error: unknown): string {
  if (error instanceof UserFacingError) return error.message
  const e = error as Partial<PostgrestError> & { name?: string }
  if (e?.code === 'P0001' && e.message) return e.message
  if (e?.code === '42501') return "You don't have permission to do that."
  if (e?.code === '23503') return 'Something this refers to was just deleted on another device. Refresh and try again.'
  if (e?.code === '23505') return 'That was already saved, perhaps on another device. Refresh to see it.'
  if (e?.code?.startsWith('23') || e?.code?.startsWith('22')) return "The server didn't accept that change. Check the details and try again."
  if (e?.name === 'TypeError' || (typeof navigator !== 'undefined' && !navigator.onLine)) {
    return "You're offline. Connect to the internet and try again."
  }
  return 'Something went wrong. Please try again.'
}

const currencyOf = (ledger: Ledger, accountID: string | null): string =>
  ledger.accounts.find((a) => a.id === accountID)?.currencyCode ?? 'USD'

// MARK: - Entries

export async function createTransaction(h: string, ledger: Ledger, d: TransactionDraft): Promise<string> {
  const errors = validateTransaction(d, ledger.categories.find((c) => c.id === d.categoryID))
  if (errors.length) fail(messagesFor(errors))
  const id = crypto.randomUUID()
  await run(supabase.from('transactions').insert({
    id, household_id: h, amount_minor_units: d.amount, kind: d.kind, date: d.date.toISOString(),
    note: d.note, payee: d.payee, currency_code: currencyOf(ledger, d.accountID), occurrence_key: '',
    account_id: d.accountID, category_id: d.categoryID,
  }))
  return id
}

export async function updateTransaction(h: string, ledger: Ledger, id: string, d: TransactionDraft): Promise<void> {
  const errors = validateTransaction(d, ledger.categories.find((c) => c.id === d.categoryID))
  if (errors.length) fail(messagesFor(errors))
  await run(supabase.from('transactions').update({
    amount_minor_units: d.amount, kind: d.kind, date: d.date.toISOString(), note: d.note, payee: d.payee,
    account_id: d.accountID, category_id: d.categoryID,
    ...(isTransfer(d.kind) ? {} : { transfer_peer_id: null }),
    ...(d.accountID ? { currency_code: currencyOf(ledger, d.accountID) } : {}),
  }).eq('id', id).eq('household_id', h))
}

export async function deleteTransaction(h: string, id: string): Promise<void> {
  await run(supabase.from('transactions').delete().eq('id', id).eq('household_id', h))
}

// MARK: - Accounts

const accountColumns = (d: AccountDraft) => ({
  name: d.name.trim(), kind: d.kind, opening_balance_minor_units: d.openingBalance, currency_code: d.currencyCode,
  symbol_name: d.symbolName, color_hex: d.colorHex, sort_index: d.sortIndex,
})

export async function createAccount(h: string, d: AccountDraft): Promise<string> {
  const errors = validateAccount(d)
  if (errors.length) fail(messagesFor(errors))
  const id = crypto.randomUUID()
  await run(supabase.from('accounts').insert({ id, household_id: h, is_archived: false, ...accountColumns(d) }))
  return id
}

export async function updateAccount(h: string, id: string, d: AccountDraft): Promise<void> {
  const errors = validateAccount(d)
  if (errors.length) fail(messagesFor(errors))
  await run(supabase.from('accounts').update(accountColumns(d)).eq('id', id).eq('household_id', h))
}

export async function setAccountArchived(h: string, id: string, isArchived: boolean): Promise<void> {
  await run(supabase.from('accounts').update({ is_archived: isArchived }).eq('id', id).eq('household_id', h))
}

export type AccountDeleteStrategy = { kind: 'reassign'; to: Account } | { kind: 'deleteTransactions' }

export async function deleteAccount(id: string, strategy: AccountDeleteStrategy): Promise<void> {
  if (strategy.kind === 'reassign' && strategy.to.id === id) fail(['Choose a different account to move these transactions to.'])
  await run(supabase.rpc('delete_account_moving', {
    target_account: id, destination: strategy.kind === 'reassign' ? strategy.to.id : null,
  }))
}

// MARK: - Categories

const categoryColumns = (d: CategoryDraft) => ({
  name: d.name.trim(), kind: d.kind, symbol_name: d.symbolName, color_hex: d.colorHex, sort_index: d.sortIndex,
})

export async function createCategory(h: string, d: CategoryDraft): Promise<string> {
  const errors = validateCategory(d)
  if (errors.length) fail(messagesFor(errors))
  const id = crypto.randomUUID()
  await run(supabase.from('categories').insert({ id, household_id: h, is_system: false, is_archived: false, ...categoryColumns(d) }))
  return id
}

export async function updateCategory(h: string, id: string, d: CategoryDraft): Promise<void> {
  const errors = validateCategory(d)
  if (errors.length) fail(messagesFor(errors))
  await run(supabase.from('categories').update(categoryColumns(d)).eq('id', id).eq('household_id', h))
}

export async function setCategoryArchived(h: string, id: string, isArchived: boolean): Promise<void> {
  await run(supabase.from('categories').update({ is_archived: isArchived }).eq('id', id).eq('household_id', h))
}

/** Moves entries and recurring items to `destination` (or Uncategorized) and drops budget limits. */
export async function deleteCategory(ledger: Ledger, id: string, destinationID: string | null): Promise<void> {
  if (ledger.categories.find((c) => c.id === id)?.isSystem) {
    fail(['This built-in category can’t be deleted. You can rename or hide it instead.'])
  }
  if (destinationID === id) fail(['Choose a different category to move these transactions to.'])
  await run(supabase.rpc('delete_category_moving', { target_category: id, destination: destinationID }))
}

// MARK: - Budgets

/** Creates the budget or updates it, making its limits exactly the draft's, in one step. */
async function saveBudget(h: string, id: string, d: BudgetDraft): Promise<void> {
  const errors = validateBudget(d)
  if (errors.length) fail(messagesFor(errors))
  await run(supabase.rpc('save_budget', {
    target_household: h, target_budget: id, budget_name: d.name.trim(),
    first_year: d.startMonth.year, first_month: d.startMonth.month,
    last_year: d.endMonth?.year ?? null, last_month: d.endMonth?.month ?? null,
    repeats: d.repeatsMonthly, total_limit: d.totalLimit, colour: d.colorHex,
    new_limits: d.limits.map((l) => ({ category_id: l.categoryID, limit_minor_units: l.limit })),
  }))
}

export async function createBudget(h: string, d: BudgetDraft): Promise<string> {
  const id = crypto.randomUUID()
  await saveBudget(h, id, d)
  return id
}

export const updateBudget = (h: string, id: string, d: BudgetDraft): Promise<void> => saveBudget(h, id, d)

export async function setBudgetActive(h: string, id: string, isActive: boolean): Promise<void> {
  await run(supabase.from('budgets').update({ is_active: isActive }).eq('id', id).eq('household_id', h))
}

export async function deleteBudget(h: string, id: string): Promise<void> {
  // Limits go with it (ON DELETE CASCADE).
  await run(supabase.from('budgets').delete().eq('id', id).eq('household_id', h))
}

// MARK: - Recurring

const ruleColumns = (d: RecurringDraft) => ({
  name: d.name.trim(), amount_minor_units: d.amount, kind: d.kind, cadence: d.cadence,
  anchor_date: d.anchorDate.toISOString(), end_date: d.endDate?.toISOString() ?? null,
  auto_post: d.autoPost, note: d.note, account_id: d.accountID, category_id: d.categoryID,
})

export async function createRule(h: string, d: RecurringDraft): Promise<string> {
  const errors = validateRecurring(d)
  if (errors.length) fail(messagesFor(errors))
  const id = crypto.randomUUID()
  const next = nextDueDate({ id, anchorDate: d.anchorDate, cadence: d.cadence, occurrenceIndex: 0, endDate: d.endDate, isActive: true })
  await run(supabase.from('recurring_rules').insert({
    id, household_id: h, occurrence_index: 0, is_active: true, ...ruleColumns(d),
    next_due_date: (next ?? d.anchorDate).toISOString(),
  }))
  return id
}

export async function updateRule(h: string, ledger: Ledger, id: string, d: RecurringDraft): Promise<void> {
  const errors = validateRecurring(d)
  if (errors.length) fail(messagesFor(errors))
  const existing = ledger.rules.find((r) => r.id === id)
  if (!existing) fail(['This recurring item was deleted on another device.'])
  const next = nextDueDate({ id, anchorDate: d.anchorDate, cadence: d.cadence, occurrenceIndex: existing.occurrenceIndex, endDate: d.endDate, isActive: existing.isActive })
  await run(supabase.from('recurring_rules').update({ ...ruleColumns(d), next_due_date: (next ?? d.anchorDate).toISOString() })
    .eq('id', id).eq('household_id', h))
}

export async function setRuleActive(h: string, ledger: Ledger, id: string, isActive: boolean): Promise<void> {
  const rule = ledger.rules.find((r) => r.id === id)
  if (!rule) fail(['This recurring item was deleted on another device.'])
  const next = nextDueDate({ ...rule, isActive }) ?? rule.anchorDate
  await run(supabase.from('recurring_rules').update({ is_active: isActive, next_due_date: next.toISOString() })
    .eq('id', id).eq('household_id', h))
}

export async function deleteRule(h: string, id: string): Promise<void> {
  // Entries it posted keep existing; their link clears (ON DELETE SET NULL).
  await run(supabase.from('recurring_rules').delete().eq('id', id).eq('household_id', h))
}

/**
 * Posts every due occurrence of auto-posting rules, as the phones do when
 * the app opens, or one occurrence of `onlyRuleID`. Ids are derived from the
 * occurrence, so a phone posting the same bill writes the same row.
 */
export async function postDue(h: string, ledger: Ledger, onlyRuleID?: string): Promise<number> {
  const plan = planPostings({
    householdID: h, rules: ledger.rules, accounts: ledger.accounts, categories: ledger.categories,
    postedKeys: ledger.postedKeys, asOf: new Date(), onlyRuleID,
  })
  if (plan.rows.length) {
    await run(supabase.from('transactions').upsert(plan.rows, { onConflict: 'id', ignoreDuplicates: true }))
  }
  for (const a of plan.advances) {
    await run(supabase.from('recurring_rules')
      .update(a.next_due_date ? { occurrence_index: a.occurrence_index, next_due_date: a.next_due_date } : { occurrence_index: a.occurrence_index })
      // Only ever forward: a phone may have advanced it since this page loaded.
      .eq('id', a.id).eq('household_id', h).lt('occurrence_index', a.occurrence_index))
  }
  return plan.rows.length
}

// MARK: - Household

export async function createHousehold(name: string): Promise<string> {
  return run(supabase.rpc('create_household', { household_name: name.trim(), seed_defaults: false }))
}

/** Null when the code is wrong, used or expired. */
export async function joinHousehold(code: string): Promise<string | null> {
  return run(supabase.rpc('accept_household_invite', { invite_code: code.trim().toUpperCase() }))
}

export async function createInvite(h: string): Promise<string> {
  return run(supabase.rpc('create_invite', { target_household: h }))
}

/**
 * First-run setup: the chosen accounts and categories, and what is in each
 * envelope today, in one step, refused if another device finished first.
 * `startingAmounts` is keyed by lower-cased trimmed category name.
 */
export async function completeSetup(
  h: string, accounts: AccountDraft[], categories: CategoryDraft[],
  startingAmounts: ReadonlyMap<string, number> = new Map(),
): Promise<void> {
  if (accounts.length === 0) fail(['Add at least one account to start.'])
  const errors = [...accounts.flatMap(validateAccount), ...categories.flatMap(validateCategory)]
  if (errors.length) fail(messagesFor(errors))
  startingAmounts.forEach(checkAmount)
  const amountFor = (c: CategoryDraft) => (c.kind === 'income' ? null : startingAmounts.get(c.name.trim().toLowerCase()) ?? null)
  const anyAmount = categories.some((c) => amountFor(c) !== null)
  await run(supabase.rpc('complete_household_setup', {
    target_household: h,
    // Their order in the list becomes their sort order.
    new_accounts: accounts.map(accountColumns),
    new_categories: categories.map((c) => ({ ...categoryColumns(c), starting_minor_units: amountFor(c) })),
    // Sent only with amounts, so setup still works before the server knows about envelopes.
    ...(anyAmount ? { starting_day: localDay(new Date()) } : {}),
  }))
}

/** Adds the accounts and categories in one go; names already there are skipped by the server too. */
export async function importAccountsAndCategories(
  h: string, accounts: AccountDraft[], categories: CategoryDraft[],
): Promise<{ accounts: number; categories: number }> {
  const errors = [...accounts.flatMap(validateAccount), ...categories.flatMap(validateCategory)]
  if (errors.length) fail(messagesFor(errors))
  if (accounts.length + categories.length === 0) fail(['There is nothing to import.'])
  const added = await run(supabase.rpc('import_accounts_and_categories', {
    target_household: h,
    new_accounts: accounts.map(accountColumns),
    new_categories: categories.map(categoryColumns),
  }))
  return added as { accounts: number; categories: number }
}

/**
 * Adds the new categories and sets the starting amount of every envelope that
 * has one, all in one save. Spending dated after `startingDay` comes out of it.
 */
export async function importCategoriesWithEnvelopes(
  h: string, rows: { category: CategoryDraft | null; name: string; startingAmount: number | null }[], startingDay: string,
): Promise<{ categories: number; amounts: number }> {
  if (rows.length === 0) fail(['There is nothing to import.'])
  const errors = rows.flatMap((r) => (r.category ? validateCategory(r.category) : []))
  if (errors.length) fail(messagesFor(errors))
  rows.forEach((r) => r.startingAmount !== null && checkAmount(r.startingAmount))
  if (!/^\d{4}-\d{2}-\d{2}$/.test(startingDay)) fail(['Choose the day the starting amounts count from.'])
  if (startingDay > localDay(new Date())) fail(['The starting day can\'t be in the future.'])
  const added = await run(supabase.rpc('import_categories_with_envelopes', {
    target_household: h,
    new_rows: rows.map((r) => ({
      ...(r.category ? categoryColumns(r.category) : { name: r.name.trim() }),
      starting_minor_units: r.startingAmount,
    })),
    starting_day: startingDay,
  }))
  return added as { categories: number; amounts: number }
}

// ------------------------------------------------------------------ envelopes

const envelopeRow = (h: string, categoryID: string, kind: 'start' | 'adjust', amount: number,
  extra: { asOf?: string; moveID?: string; note?: string } = {}) => ({
  id: crypto.randomUUID(), household_id: h, category_id: categoryID, kind, amount_minor_units: amount,
  as_of: extra.asOf ?? null, move_id: extra.moveID ?? null, note: extra.note?.trim().slice(0, 200) || null,
})

function checkAmount(amount: number) {
  if (!Number.isInteger(amount) || Math.abs(amount) > MAX_AMOUNT) fail(['Enter a smaller amount.'])
}

/** Sets what is in each envelope today, in one save. Spending dated after `asOf` comes out of it. */
export async function setEnvelopeAmounts(h: string, amounts: { categoryID: string; amount: number }[], asOf: string): Promise<void> {
  if (amounts.length === 0) return
  amounts.forEach((a) => checkAmount(a.amount))
  await run(supabase.from('envelope_entries').insert(amounts.map((a) => envelopeRow(h, a.categoryID, 'start', a.amount, { asOf }))))
}

/** Adds money to an envelope (positive) or takes it out (negative). */
export async function adjustEnvelope(h: string, categoryID: string, amount: number, note = ''): Promise<void> {
  checkAmount(amount)
  if (amount === 0) fail(['Enter an amount greater than zero.'])
  await run(supabase.from('envelope_entries').insert(envelopeRow(h, categoryID, 'adjust', amount, { note })))
}

/** Moves money from one envelope to another; both halves are saved together or not at all. */
export async function moveBetweenEnvelopes(h: string, fromID: string, toID: string, amount: number): Promise<void> {
  checkAmount(amount)
  if (amount <= 0) fail(['Enter an amount greater than zero.'])
  if (fromID === toID) fail(['Choose a different envelope to move the money to.'])
  const moveID = crypto.randomUUID()
  await run(supabase.from('envelope_entries').insert([
    envelopeRow(h, fromID, 'adjust', -amount, { moveID }),
    envelopeRow(h, toID, 'adjust', amount, { moveID }),
  ]))
}

/** Undoes an entry; for a move, both halves. */
export async function undoEnvelopeEntry(h: string, entry: { id: string; moveID: string | null }): Promise<void> {
  const request = supabase.from('envelope_entries').delete().eq('household_id', h)
  await run(entry.moveID ? request.eq('move_id', entry.moveID) : request.eq('id', entry.id))
}

/** Marks lines as reconciled (checked against the bank) or not. Envelopes only count reconciled lines. */
export async function setReconciled(h: string, ids: readonly string[], isReconciled: boolean): Promise<number> {
  let done = 0
  for (let i = 0; i < ids.length; i += 100) {
    try {
      const rows = await run(supabase.from('transactions').update({ is_reconciled: isReconciled })
        .eq('household_id', h).in('id', ids.slice(i, i + 100)).select('id'))
      done += (rows as unknown[]).length
    } catch (e) {
      if (done === 0) throw e
      fail([`${done} of ${ids.length} lines were changed before something went wrong. Try the rest again.`])
    }
  }
  return done
}

export async function eraseHousehold(h: string, confirmName: string): Promise<void> {
  await run(supabase.rpc('erase_household', { target_household: h, confirm_name: confirmName }))
}

/** Deletes the login and every household the person created, then signs out here. */
export async function deleteMyAccount(): Promise<void> {
  const { data, error } = await supabase.functions.invoke<{ deleted: boolean }>('delete-account')
  if (error) {
    if (error instanceof FunctionsHttpError) fail(["Your account wasn't deleted. Please try again."])
    throw error
  }
  if (!data?.deleted) fail(["Your account wasn't deleted. Please try again."])
  await supabase.auth.signOut({ scope: 'local' })
}
