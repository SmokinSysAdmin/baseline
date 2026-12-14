import { describe, expect, it } from 'vitest'
import { CSVError, readCSV } from './csv'
import { decodeMapping } from './mapping'
import { cleanDescription, parseAmount, parseDate, parseRows } from './parse'
import { BANK_PRESETS, detectPreset, guessMapping } from './presets'
import acu from './fixtures/acu.csv?raw'
import acuExcel from './fixtures/acu-excel.csv?raw'
import pc from './fixtures/pc-financial.csv?raw'
import rbc from './fixtures/rbc-visa.csv?raw'
import rcu from './fixtures/rcu.csv?raw'
import scotia from './fixtures/scotia-visa.csv?raw'
import scotiaExcel from './fixtures/scotia-visa-excel.csv?raw'
import expected from './fixtures/expected.json'

// The fixtures are made-up files in each bank's exact layout. `expected.json`
// was computed by an independent script, and the iPhone app's tests check the
// same files against the same expectations, so a file gives the same lines and
// fingerprints wherever it is imported.

const files: Record<string, string> = {
  'rcu.csv': rcu, 'acu.csv': acu, 'scotia-visa.csv': scotia, 'rbc-visa.csv': rbc, 'pc-financial.csv': pc,
}

describe('readCSV', () => {
  it('handles quotes, doubled quotes, embedded commas and line breaks', () => {
    expect(readCSV('a,"b, c","say ""hi""","x\ny"\r\n1,2,3,4')).toEqual([
      ['a', 'b, c', 'say "hi"', 'x\ny'], ['1', '2', '3', '4'],
    ])
  })
  it('drops a byte-order mark and rows of empty cells', () => {
    expect(readCSV('﻿a,b\n,,\n , \nc,d\n')).toEqual([['a', 'b'], ['c', 'd']])
  })
  it('refuses a row with more than 100 columns', () => {
    expect(() => readCSV(','.repeat(150))).toThrow(CSVError)
  })
  it('refuses an unterminated quote', () => {
    expect(() => readCSV('a,"b\n')).toThrow(CSVError)
  })
})

describe('parseDate', () => {
  it.each([
    ['2026-12-04', 'yyyy-MM-dd', '2026-12-04'],
    ['12/9/2026', 'M/d/yyyy', '2026-12-09'],
    ['9/12/2026', 'd/M/yyyy', '2026-12-09'],
    ['09-Dec-26', 'dd-MMM-yy', '2026-12-09'],
    ['Dec 09, 2026', 'MMM d, yyyy', '2026-12-09'],
    ['Sept 9, 2026', 'MMM d, yyyy', '2026-09-09'],
  ] as const)('reads %s as %s', (text, format, want) => {
    expect(parseDate(text, format)).toBe(want)
  })
  it.each([['31-Nov-26', 'dd-MMM-yy'], ['2/30/2026', 'M/d/yyyy'], ['2026-13-01', 'yyyy-MM-dd'], ['soon', 'M/d/yyyy']] as const)(
    'refuses %s', (text, format) => expect(parseDate(text, format)).toBeNull())
})

describe('parseAmount', () => {
  it.each([
    ['$1,489.75', 148975], ['-$18.86', -1886], ['$-18.86', -1886], ['(18.86)', -1886],
    ['58.0', 5800], ['625', 62500], ['', 0], [' 4.5 ', 450], ['+3.00', 300],
  ])('reads %s as %d cents', (text, cents) => expect(parseAmount(text)).toBe(cents))
  it.each(['1.234', 'abc', '1,2', '--5', '12345678901234'])('refuses %s', (text) => expect(parseAmount(text)).toBeNull())
})

describe('the five built-in banks', () => {
  it.each(Object.keys(files))('%s is recognised and read exactly as expected', async (name) => {
    const want = expected[name as keyof typeof expected]
    const rows = readCSV(files[name])
    const preset = detectPreset(rows)
    expect(preset?.id).toBe(want.preset)
    const result = await parseRows(rows, preset!.mapping)
    expect(result.lines).toEqual(want.lines)
    expect(result.skipped.map((s) => s.row)).toEqual(want.skippedRows)
  })

  it('tells identical lines in one file apart', async () => {
    const rows = readCSV(scotia)
    const { lines } = await parseRows(rows, detectPreset(rows)!.mapping)
    expect(lines[1].fingerprint).not.toBe(lines[2].fingerprint)
  })

  it('gives the same fingerprint when an overlapping file is imported again', async () => {
    const rows = readCSV(acu)
    const mapping = detectPreset(rows)!.mapping
    const full = await parseRows(rows, mapping)
    const partial = await parseRows([rows[0], ...rows.slice(2)], mapping)
    expect(partial.lines.map((l) => l.fingerprint)).toEqual(full.lines.slice(1).map((l) => l.fingerprint))
  })

  it.each([['acu.csv', acuExcel], ['scotia-visa.csv', scotiaExcel]])(
    '%s saved again by Excel reads the same and never imports twice', async (name, text) => {
      const want = expected[name as keyof typeof expected]
      const rows = readCSV(text)
      const result = await parseRows(rows, detectPreset(rows)!.mapping)
      expect(result.lines.map(({ date, amount, fingerprint }) => ({ date, amount, fingerprint })))
        .toEqual(want.lines.map(({ date, amount, fingerprint }) => ({ date, amount, fingerprint })))
    })

  it('reads an RCU file whose dates Excel rewrote with the full year', async () => {
    const plain = readCSV(rcu)
    const fullYear = plain.map((r) => [r[0].replace(/-(\d{2})$/, '-20$1'), ...r.slice(1)])
    expect(fullYear[0][0]).toMatch(/-20\d{2}$/)
    const result = await parseRows(fullYear, detectPreset(fullYear)!.mapping)
    expect(result.lines).toEqual(expected['rcu.csv'].lines)
  })

  it('reads an RCU file that still has the account number in its first column', async () => {
    const plain = readCSV(rcu)
    const withAccount = plain.map((r) => ['000012345678-002-cheq -00001', ...r])
    const preset = detectPreset(withAccount)
    expect(preset?.name).toBe('RCU')
    const result = await parseRows(withAccount, preset!.mapping)
    expect(result.lines).toEqual(expected['rcu.csv'].lines)
  })

  it('stores every preset mapping in a form decodeMapping accepts', () => {
    for (const p of BANK_PRESETS) expect(decodeMapping(JSON.parse(JSON.stringify(p.mapping)))).toEqual(p.mapping)
  })
})

describe('an unknown bank', () => {
  it('gets a best guess from its header row', () => {
    const rows = readCSV('Posted Date,Payee,Withdrawal,Deposit,Balance\n2026-12-01,Shop,10.00,,90.00\n')
    expect(guessMapping(rows)).toEqual({
      version: 1, hasHeader: true, date: 0, dateFormat: 'yyyy-MM-dd', description: [1],
      amount: { kind: 'split', debit: 2, credit: 3 }, balance: 4, skip: null,
    })
    expect(detectPreset(rows)).toBeNull()
  })
  it('gets no guess without a date column', () => {
    expect(guessMapping(readCSV('Name,Value\nA,1\n'))).toBeNull()
  })
})

describe('decodeMapping', () => {
  it.each([null, [], { version: 2 }, { ...BANK_PRESETS[1].mapping, date: -1 }, { ...BANK_PRESETS[1].mapping, dateFormat: 'yy' }])(
    'refuses %j', (raw) => expect(decodeMapping(raw)).toBeNull())
})

it('cleanDescription collapses padding', () => {
  expect(cleanDescription('  Pre-Authorized Credit        Shop   ')).toBe('Pre-Authorized Credit Shop')
})
