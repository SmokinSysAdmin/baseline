import { describe, expect, it } from 'vitest'
import { readCSV } from './csv'
import {
  ACCOUNTS_TEMPLATE, CATEGORIES_TEMPLATE, CATEGORIES_WITH_AMOUNTS_TEMPLATE, existingCategories, readAccountsFile,
  readCategoriesFile, readCategoriesWithAmounts,
} from './setupFile'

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

describe('the categories file with envelope amounts', () => {
  const household = [
    { name: 'Groceries', kind: 'expense' as const, isSystem: false, isArchived: false },
    { name: 'Pay', kind: 'income' as const, isSystem: false, isArchived: false },
    { name: 'Uncategorized', kind: 'both' as const, isSystem: true, isArchived: false },
    { name: 'Old', kind: 'expense' as const, isSystem: false, isArchived: true },
    { name: 'Twice', kind: 'expense' as const, isSystem: false, isArchived: false },
    { name: 'twice ', kind: 'expense' as const, isSystem: false, isArchived: false },
  ]
  const context = {
    names: new Set(household.map((c) => c.name.trim().toLowerCase())),
    currency: 'CAD',
    existing: existingCategories(household),
  }
  const read = (file: string) => {
    const result = readCategoriesWithAmounts(readCSV(file), context)
    if (!result.ok) throw new Error(result.message)
    return result.rows
  }

  it('reads the template it offers', () => {
    const rows = read(CATEGORIES_WITH_AMOUNTS_TEMPLATE)
    expect(rows.map((r) => [r.name, r.status, r.draft?.startingAmount])).toEqual([
      ['Groceries', 'update', 45000],
      ['Clothing', 'new', 12000],
      ['Gifts', 'new', null],
      ['Pay', 'exists', undefined],
    ])
  })

  it('adds new categories with or without an amount, and allows an overspent start', () => {
    const rows = read('Name,Type,Starting amount\nFuel,Spending,"$1,200.50"\nFun,Spending,-25\nRent,Spending,\nBonus,Income,\n')
    expect(rows.map((r) => [r.status, r.draft?.category?.name, r.draft?.startingAmount])).toEqual([
      ['new', 'Fuel', 120050], ['new', 'Fun', -2500], ['new', 'Rent', null], ['new', 'Bonus', null],
    ])
  })

  it('sets an existing envelope once, and leaves one without an amount alone', () => {
    const rows = read('Name,Starting amount\n groceries ,10\nGROCERIES,20\n')
    expect(rows.map((r) => [r.status, r.draft?.startingAmount, r.draft?.category])).toEqual([
      ['update', 1000, null], ['repeat', undefined, undefined],
    ])
    expect(read('Name,Starting amount\nGroceries,\n')[0].status).toBe('exists')
  })

  it('works without a starting amount column', () => {
    expect(read('Name,Type\nGroceries,Spending\nTea,Spending\n').map((r) => [r.status, r.draft?.startingAmount]))
      .toEqual([['exists', undefined], ['new', null]])
  })

  it('explains amounts that cannot be set', () => {
    const rows = read('Name,Type,Starting amount\nPay,Income,5\nUncategorized,Both,5\nOld,,5\nTwice,,5\nSide job,Income,5\nTea,,lots\nBig,,99999999999\n')
    expect(rows.map((r) => [r.status, r.problems])).toEqual([
      ['error', ['Pay is an income category, so it has no envelope. Leave its starting amount empty.']],
      ['error', ['Uncategorized is the built-in fallback category, so it has no envelope. Leave its starting amount empty.']],
      ['error', ['Old is archived. Restore it before setting its envelope, or leave its starting amount empty.']],
      ['error', ['Twice matches more than one of your categories. Rename one of them first.']],
      ['error', ['Income categories have no envelope. Leave the starting amount empty.']],
      ['error', ['The starting amount "lots" is not an amount.']],
      ['error', ['The starting amount is too large.']],
    ])
  })
})
