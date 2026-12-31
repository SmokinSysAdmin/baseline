import { describe, expect, it } from 'vitest'
import type { Category } from '../domain/types'
import type { ParsedLine } from './parse'
import {
  applyCategory, applyInclude, applyTransfer, bankDate, buildReview, kindOf, rangeBetween, setLine, summarise, toImportRows,
} from './review'

const line = (fingerprint: string, amount: number, date = '2026-12-04'): ParsedLine =>
  ({ row: 1, date, description: `line ${fingerprint}`, amount, balance: null, fingerprint })
const cat = (id: string, kind: Category['kind']): Category =>
  ({ id, name: id, kind, symbolName: 'x', colorHex: '#000000', isSystem: false, sortIndex: 0, isArchived: false })

const groceries = cat('groceries', 'expense')
const pay = cat('pay', 'income')
const lines = [line('a', -1000), line('b', -2000), line('c', 50000), line('d', -300), line('e', 41303)]
const review = () => buildReview(lines, new Set(['d']))
const all = new Set(['a', 'b', 'c', 'd', 'e'])

describe('the import review', () => {
  it('marks lines already imported and leaves them out', () => {
    const rows = review()
    expect(rows.map((r) => r.duplicate)).toEqual([false, false, false, true, false])
    expect(rows.map((r) => r.include)).toEqual([true, true, true, false, true])
  })

  it('reads direction from the sign, and transfers from the mark', () => {
    expect(kindOf({ line: line('x', -5), transfer: false })).toBe('expense')
    expect(kindOf({ line: line('x', 5), transfer: false })).toBe('income')
    expect(kindOf({ line: line('x', -5), transfer: true })).toBe('transfer_out')
    expect(kindOf({ line: line('x', 5), transfer: true })).toBe('transfer_in')
  })

  it('shift-click ticks every new line between two rows, in either direction', () => {
    expect(rangeBetween(review(), 'e', 'b')).toEqual(['b', 'c', 'e'])
    expect(rangeBetween(review(), 'a', 'zz')).toEqual([])
  })

  it('categorises every ticked line the category suits, and counts the rest', () => {
    // A spending category suits money in too: it's a refund.
    const spending = applyCategory(review(), all, groceries)
    expect(spending.notApplied).toBe(0)
    expect(spending.rows.filter((r) => r.categoryID === 'groceries')).toHaveLength(4) // not the duplicate
    // An income category only suits money in.
    const income = applyCategory(review(), all, pay)
    expect(income.rows.filter((r) => r.categoryID === 'pay')).toHaveLength(2)
    expect(income.notApplied).toBe(2) // the two lines of money out; the duplicate is not counted
  })

  it('marking a transfer clears the category, and a category clears the transfer', () => {
    const categorised = applyCategory(review(), new Set(['a']), groceries).rows
    const transferred = applyTransfer(categorised, new Set(['a', 'e']), true)
    expect(transferred[0]).toMatchObject({ transfer: true, categoryID: null })
    expect(applyCategory(transferred, new Set(['a']), groceries).rows[0]).toMatchObject({ transfer: false, categoryID: 'groceries' })
    expect(setLine(categorised, 'a', { transfer: true })[0].categoryID).toBeNull()
  })

  it('never changes a duplicate', () => {
    const rows = applyInclude(applyTransfer(review(), all, true), all, true)
    expect(rows[3]).toEqual(review()[3])
  })

  it('summarises what will happen', () => {
    let rows = applyCategory(review(), new Set(['a']), groceries).rows
    rows = applyTransfer(rows, new Set(['e']), true)
    rows = applyInclude(rows, new Set(['b']), false)
    expect(summarise(rows)).toEqual({ toImport: 3, duplicates: 1, leftOut: 1, uncategorized: 1, transfers: 1 })
  })

  it('builds unreconciled rows with positive amounts and the right kinds', () => {
    let rows = applyCategory(review(), new Set(['a']), groceries).rows
    rows = applyTransfer(rows, new Set(['e']), true)
    let n = 0
    const out = toImportRows(rows, { householdID: 'h', accountID: 'acc', currencyCode: 'CAD', uncategorizedID: 'unc' }, () => `id${++n}`)
    expect(out.map((r) => [r.kind, r.amount_minor_units, r.category_id, r.import_fingerprint])).toEqual([
      ['expense', 1000, 'groceries', 'a'],
      ['expense', 2000, 'unc', 'b'],
      ['income', 50000, 'unc', 'c'],
      ['transfer_in', 41303, null, 'e'],
    ])
    expect(out.every((r) => r.is_reconciled === false && r.account_id === 'acc' && r.currency_code === 'CAD')).toBe(true)
  })

  it('keeps the bank date on the same calendar day in any time zone', () => {
    const d = bankDate('2026-03-08')
    expect([d.getFullYear(), d.getMonth() + 1, d.getDate(), d.getHours()]).toEqual([2026, 3, 8, 12])
  })
})
