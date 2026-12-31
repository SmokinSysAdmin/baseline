import { describe, expect, it } from 'vitest'
import type { ImportMapping } from './mapping'
import { guessFromContent, mappingFromRoles, previewRows, rolesFromMapping, type ColumnRole } from './columns'

const single: ImportMapping = {
  version: 1, hasHeader: true, date: 1, dateFormat: 'M/d/yyyy', description: [2],
  amount: { kind: 'single', column: 3, negate: true }, balance: 4, skip: null,
}

describe('column roles', () => {
  it('turns a mapping into one role per column and back', () => {
    const roles = rolesFromMapping(single, 6)
    expect(roles).toEqual(['ignore', 'date', 'description', 'amount', 'balance', 'ignore'])
    const back = mappingFromRoles(roles, { hasHeader: true, dateFormat: 'M/d/yyyy', negate: true, skip: null })
    expect(back).toEqual({ ok: true, mapping: single })
  })

  it('reads money out and money in as separate columns', () => {
    const result = mappingFromRoles(['date', 'description', 'ignore', 'moneyOut', 'moneyIn', 'balance'],
      { hasHeader: false, dateFormat: 'dd-MMM-yy', negate: false, skip: null })
    expect(result.ok && result.mapping.amount).toEqual({ kind: 'split', debit: 3, credit: 4 })
  })

  it('joins several description columns in order', () => {
    const result = mappingFromRoles(['description', 'date', 'description', 'amount'],
      { hasHeader: true, dateFormat: 'M/d/yyyy', negate: false, skip: null })
    expect(result.ok && result.mapping.description).toEqual([0, 2])
  })

  it('says plainly what is missing', () => {
    const result = mappingFromRoles(['ignore', 'moneyOut', 'date', 'date'],
      { hasHeader: true, dateFormat: 'M/d/yyyy', negate: false, skip: null })
    expect(result.ok).toBe(false)
    expect(!result.ok && result.problems).toEqual([
      'Only one column can be the date.',
      'Choose a description column.',
      'Money out needs a money-in column too.',
    ])
  })

  it('refuses an amount column alongside money out and money in', () => {
    const result = mappingFromRoles(['date', 'description', 'amount', 'moneyOut', 'moneyIn'],
      { hasHeader: true, dateFormat: 'M/d/yyyy', negate: false, skip: null })
    expect(!result.ok && result.problems).toEqual(['Use one amount column, or money out and money in, not both.'])
  })

  it('keeps the skip rule only while its column is still in the file', () => {
    const skip = { column: 4, values: ['pending'] }
    const roles: ColumnRole[] = ['ignore', 'date', 'description', 'ignore', 'ignore', 'ignore', 'amount']
    const result = mappingFromRoles(roles, { hasHeader: true, dateFormat: 'yyyy-MM-dd', negate: true, skip })
    expect(result.ok && result.mapping.skip).toEqual(skip)
  })
})

describe('guessing a file with no column names', () => {
  // An RCU-style file with the account number still in column A.
  const rcu = [
    ['000017195233-002-cheq -00001', '09-Dec-26', 'Online Transfer DR', '', '625', '', '10137.13'],
    ['000017195233-002-cheq -00001', '08-Dec-26', 'Grocery Store Purchase', '', '42.5', '', '10762.13'],
    ['000017195233-002-cheq -00001', '20-Nov-26', 'Pre-Authorized Credit Employer', '', '', '255', '10804.63'],
  ]

  it('finds the date, description, money out, money in and balance', () => {
    const guess = guessFromContent(rcu)
    expect(guess.hasHeader).toBe(false)
    expect(guess.dateFormat).toBe('dd-MMM-yy')
    expect(guess.roles).toEqual(['ignore', 'date', 'description', 'ignore', 'moneyOut', 'moneyIn', 'balance'])
  })

  it('takes the first row as column names when it holds no date', () => {
    const guess = guessFromContent([['Posted', 'Payee', 'Amount'], ['12/4/2026', 'Coffee', '-4.50'], ['12/5/2026', 'Pay', '900']])
    expect(guess.hasHeader).toBe(true)
    expect(guess.roles).toEqual(['date', 'description', 'amount'])
  })
})

describe('preview', () => {
  it('shows how the first lines will read, and why a line cannot be read', () => {
    const rows = [['Date', 'Desc', 'Amount'], ['12/4/2026', 'Coffee', '4.50'], ['soon', 'Pay', '900']]
    const mapping: ImportMapping = {
      version: 1, hasHeader: true, date: 0, dateFormat: 'M/d/yyyy', description: [1],
      amount: { kind: 'single', column: 2, negate: true }, balance: null, skip: null,
    }
    expect(previewRows(rows, mapping, 5)).toEqual([
      { row: 2, ok: true, date: '2026-12-04', amount: -450, description: 'Coffee', balance: null },
      { row: 3, ok: false, reason: 'The date "soon" could not be read.' },
    ])
  })
})

describe('guessing money out and money in from a sample with only purchases', () => {
  it('pairs the part-filled column with the empty one beside it', () => {
    const rows = [
      ['09-Dec-26', 'Online Transfer DR', '625', '', '10137.13'],
      ['08-Dec-26', 'Grocery Store Purchase', '42.5', '', '10762.13'],
      ['07-Dec-26', 'Fee', '', '', '10804.63'],
    ]
    expect(guessFromContent(rows).roles).toEqual(['date', 'description', 'moneyOut', 'moneyIn', 'balance'])
  })
})
