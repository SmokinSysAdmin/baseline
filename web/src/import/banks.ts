import type { ImportProfile } from '../data/imports'
import { draftFromGuess, draftFromMapping, fileWidth, previewRows, type LayoutDraft } from './columns'
import { columnsUsed, type ImportMapping } from './mapping'
import { headerSignature } from './parse'
import { detectPreset } from './presets'

// Choosing which of the household's banks a file came from.

export const NEW_BANK = 'new'
export const GUESS = 'guess'

const PRESET_LABELS: Record<string, string> = { 'rcu-with-account': 'RCU (account number in column A)' }
export const presetLabel = (id: string, name: string) => PRESET_LABELS[id] ?? name

/** The banks whose saved layout matches this file, best first. */
export function banksMatching(rows: string[][], banks: readonly ImportProfile[]): ImportProfile[] {
  return banks.filter((b) => b.headerSignature === headerSignature(rows, b.mapping.hasHeader))
}

/** Why a saved layout can't read this file, or null when it can. */
export function whyNotFit(mapping: ImportMapping, rows: string[][]): string | null {
  const needed = Math.max(...columnsUsed(mapping)) + 1
  const width = fileWidth(rows)
  if (needed > width) return `It reads ${needed} columns, and this file has ${width}.`
  const preview = previewRows(rows, mapping, 20)
  if (preview.some((p) => p.ok)) return null
  const first = preview.find((p) => !p.ok && !p.quiet)
  return first && !first.ok ? first.reason : 'None of the first lines could be read.'
}

/** Whether a saved layout can read this file at all. */
export const layoutFits = (mapping: ImportMapping, rows: string[][]): boolean => whyNotFit(mapping, rows) === null

/** A new bank starts from a built-in bank this file looks like, or from Baseline's guess. */
export function startingDraft(rows: string[][]): { draft: LayoutDraft; from: string; name: string } {
  const preset = detectPreset(rows)
  return preset
    ? { draft: draftFromMapping(preset.mapping, rows), from: preset.id, name: preset.name }
    : { draft: draftFromGuess(rows), from: GUESS, name: '' }
}


/** What a bank's layout reads, in words, for the list of banks. */
export function describeLayout(m: ImportMapping): string {
  const parts = ['Date', 'Description']
  parts.push(m.amount.kind === 'single' ? 'Amount' : 'Money out and money in')
  if (m.balance !== null) parts.push('Balance')
  const header = m.hasHeader ? 'first row holds column names' : 'no column names'
  return `${parts.join(', ')} · ${header}`
}
