import { describe, expect, it } from 'vitest'
import type { ImportProfile } from '../data/imports'
import { banksMatching, GUESS, layoutFits, startingDraft } from './banks'
import { readCSV } from './csv'
import { mappingFromRoles } from './columns'
import rcu from './fixtures/rcu.csv?raw'
import acu from './fixtures/acu.csv?raw'
import { detectPreset } from './presets'

const rcuRows = readCSV(rcu)
const acuRows = readCSV(acu)
const bank = (id: string, rows: string[][]): ImportProfile => {
  const mapping = detectPreset(rows)!.mapping
  return { id, name: id, headerSignature: rows === rcuRows ? 'columns:6' : 'unique id|date|description|amount|balance', mapping, accountID: null }
}

describe('choosing a bank for a file', () => {
  it('offers the banks whose layout matches the file, even when two share it', () => {
    const banks = [bank('RCU Chequing', rcuRows), bank('ACU', acuRows), bank('RCU Savings', rcuRows)]
    expect(banksMatching(rcuRows, banks).map((b) => b.id)).toEqual(['RCU Chequing', 'RCU Savings'])
  })

  it('knows when a saved layout cannot read a file', () => {
    expect(layoutFits(bank('RCU', rcuRows).mapping, rcuRows)).toBe(true)
    expect(layoutFits(bank('RCU', rcuRows).mapping, acuRows)).toBe(false)
  })

  it('starts a new bank from the built-in bank the file looks like', () => {
    const start = startingDraft(acuRows)
    expect(start.from).toBe('acu')
    expect(start.name).toBe('ACU')
    expect(mappingFromRoles(start.draft.roles, start.draft.options)).toEqual({ ok: true, mapping: detectPreset(acuRows)!.mapping })
  })

  it("starts from Baseline's guess for a bank it has never seen", () => {
    const rows = readCSV('Posted,Payee,Amount\n12/4/2026,Coffee,-4.50\n12/5/2026,Pay,900\n')
    const start = startingDraft(rows)
    expect(start.from).toBe(GUESS)
    expect(start.draft.roles).toEqual(['date', 'description', 'amount'])
  })
})
