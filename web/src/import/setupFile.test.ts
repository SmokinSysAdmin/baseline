import { describe, expect, it } from 'vitest'
import { readCSV } from './csv'
import { ACCOUNTS_TEMPLATE, CATEGORIES_TEMPLATE, readAccountsFile, readCategoriesFile } from './setupFile'

const existing = { names: new Set(['chequing']), currency: 'CAD' }

describe('the accounts file', () => {
  it('reads the template it offers', () => {
    const result = readAccountsFile(readCSV(ACCOUNTS_TEMPLATE), { names: new Set(), currency: 'CAD' })
    expect(result.ok).toBe(true)
    expect(result.ok && result.rows.every((r) => r.status === 'new')).toBe(true)
  })

  it('reads names, types, opening balances and currencies', () => {
    const file = 'Account Name,Type,Opening Balance,Currency\nSavings,Savings,"$1,250.50",\nVisa,Credit card,(400.00),usd\nWallet,cash,,\n'
    const result = readAccountsFile(readCSV(file), existing)
    if (!result.ok) throw new Error(result.message)
    expect(result.rows.map((r) => r.draft && [r.draft.name, r.draft.kind, r.draft.openingBalance, r.draft.currencyCode, r.draft.symbolName]))
      .toEqual([
        ['Savings', 'cash', 125050, 'CAD', 'building.columns.fill'],
        ['Visa', 'card', -40000, 'USD', 'creditcard.fill'],
        ['Wallet', 'cash', 0, 'CAD', 'banknote.fill'],
      ])
  })

  it('marks names already in Baseline, or repeated in the file, and explains bad rows', () => {
    const file = 'Name,Type,Opening balance\n Chequing ,Bank,10\nCar loan,Mortgage,5\nHoliday,Bank,lots\n,Bank,1\nTrip,Bank,2\n trip ,Card,3\n'
    const result = readAccountsFile(readCSV(file), existing)
    if (!result.ok) throw new Error(result.message)
    expect(result.rows.map((r) => [r.row, r.status, r.problems])).toEqual([
      [2, 'exists', []],
      [3, 'error', ['Type must be Bank, Card or Cash.']],
      [4, 'error', ['The opening balance "lots" is not an amount.']],
      [5, 'error', ['Enter a name.']],
      [6, 'new', []],
      [7, 'repeat', []],
    ])
  })

  it('needs a Name column', () => {
    const result = readAccountsFile(readCSV('Type,Balance\nBank,1\n'), existing)
    expect(result).toEqual({ ok: false, message: 'The file needs a "Name" column. Download the template to see the layout.' })
  })

  it('refuses very large files', () => {
    const file = 'Name\n' + Array.from({ length: 501 }, (_, i) => `A${i}`).join('\n')
    expect(readAccountsFile(readCSV(file), existing).ok).toBe(false)
  })
})

describe('the categories file', () => {
  it('reads the template it offers', () => {
    const result = readCategoriesFile(readCSV(CATEGORIES_TEMPLATE), { names: new Set(), currency: 'CAD' })
    expect(result.ok && result.rows.every((r) => r.status === 'new')).toBe(true)
  })

  it('reads spending, income and both', () => {
    const result = readCategoriesFile(readCSV('Category,Type\nGroceries,Spending\nPay,income\nGifts,Both\nFuel,\n'), existing)
    if (!result.ok) throw new Error(result.message)
    expect(result.rows.map((r) => r.draft?.kind)).toEqual(['expense', 'income', 'both', 'expense'])
  })

  it('explains an unknown type', () => {
    const result = readCategoriesFile(readCSV('Name,Type\nGroceries,Food\n'), existing)
    expect(result.ok && result.rows[0].problems).toEqual(['Type must be Spending, Income or Both.'])
  })
})
