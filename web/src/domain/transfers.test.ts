import { describe, expect, it } from 'vitest'
import { balanceOf, cashflow } from './calculators'
import { formatAmount } from './money'
import type { Account, Transaction } from './types'
import { categoryAllows, isTransfer, signOf } from './types'
import { validateTransaction } from './validation'
import { toTransaction } from '../data/rows'

// Transfers move money between the household's own accounts: balances change,
// nothing else does. Mirrors BaselineTests/Domain/TransferTests.swift.

const day = new Date(2027, 1, 15, 12)
const account = (id: string, openingBalance: number): Account => ({
  id, name: id, kind: 'cash', openingBalance, currencyCode: 'CAD', symbolName: 'x', colorHex: '#000000', sortIndex: 0, isArchived: false,
})
const tx = (kind: Transaction['kind'], amount: number, accountID: string | null = null): Transaction => ({
  id: crypto.randomUUID(), amount, kind, date: day, note: '', payee: '', accountID, accountName: '', categoryID: null,
  categoryName: '', categorySymbolName: '', categoryColorHex: '', currencyCode: 'CAD', originRuleID: null,
  isReconciled: true, importFingerprint: null, transferPeerID: null,
})

describe('transfers', () => {
  it('have a direction', () => {
    expect(signOf('transfer_in')).toBe(1)
    expect(signOf('transfer_out')).toBe(-1)
    expect(isTransfer('transfer_in')).toBe(true)
    expect(isTransfer('income')).toBe(false)
  })

  it('move both balances in a card payment', () => {
    const chequing = account('chq', 50_000)
    const visa = account('visa', -25_000)
    const moves = [tx('transfer_out', 20_000, 'chq'), tx('transfer_in', 20_000, 'visa')]
    expect(balanceOf(chequing, moves)).toBe(30_000)
    expect(balanceOf(visa, moves)).toBe(-5_000)
  })

  it('are neither income nor spending', () => {
    const range = { start: new Date(2027, 0, 1), end: new Date(2027, 3, 1) }
    const summary = cashflow([tx('transfer_out', 20_000), tx('transfer_in', 20_000), tx('expense', 1_000)], range)
    expect(summary.income).toBe(0)
    expect(summary.expenses).toBe(1_000)
  })

  it('let money in take a spending category, but never money out an income one', () => {
    expect(categoryAllows('expense', 'income')).toBe(true)
    expect(categoryAllows('income', 'expense')).toBe(false)
  })

  it('take no category', () => {
    for (const c of ['expense', 'income', 'both'] as const) {
      expect(categoryAllows(c, 'transfer_in')).toBe(false)
      expect(categoryAllows(c, 'transfer_out')).toBe(false)
    }
    const draft = { amount: 100, kind: 'transfer_out' as const, date: day, note: '', payee: '', accountID: 'chq', categoryID: null }
    expect(validateTransaction(draft, undefined, day)).toEqual([])
    expect(validateTransaction({ ...draft, categoryID: 'food' }, undefined, day)).toContain('categoryKindMismatch')
  })

  it('are signed for display', () => {
    expect(formatAmount(500, 'transfer_out', 'USD', 'minusOnly', 'en-US')).toContain('-')
    expect(formatAmount(500, 'transfer_in', 'USD', 'alwaysShowPlus', 'en-US')).toContain('+')
  })

  it('show as Transfer rather than Uncategorized, and read the new columns', () => {
    const row = {
      id: 't', amount_minor_units: 100, kind: 'transfer_in', date: day.toISOString(), note: '', payee: '',
      currency_code: 'CAD', origin_rule_id: null, account_id: null, category_id: null, occurrence_key: '',
      is_reconciled: false, import_fingerprint: 'ab'.repeat(32), transfer_peer_id: 'p',
    }
    const t = toTransaction(row, new Map(), new Map())
    expect(t.kind).toBe('transfer_in')
    expect(t.categoryName).toBe('Transfer')
    expect(t.isReconciled).toBe(false)
    expect(t.transferPeerID).toBe('p')
  })
})
