import { useEffect, useState } from 'react'
import { Link } from 'react-router'
import { ErrorText, Field } from '../../components/forms'
import { createBank, updateBank, type ImportProfile } from '../../data/imports'
import { describeError } from '../../data/mutations'
import { draftFromGuess, draftFromMapping, mappingFromRoles, type LayoutDraft } from '../../import/columns'
import { banksMatching, GUESS, NEW_BANK, presetLabel, startingDraft, whyNotFit } from '../../import/banks'
import { headerSignature } from '../../import/parse'
import { BANK_PRESETS } from '../../import/presets'
import { ColumnMapper } from './ColumnMapper'

/**
 * Step 2 of an import: which of the household's banks this file is from, or a
 * new bank, set up by matching its columns. A bank is saved before any line
 * is read, so the next file from it needs no setup.
 */
export function BankStep({ householdID, rows, banks, choice, accountID, currency, onChoose, onSaved, onEditing }: {
  householdID: string
  rows: string[][]
  banks: ImportProfile[]
  choice: string
  accountID: string | null
  currency: string
  onChoose: (choice: string) => void
  /** After a bank is created or its columns change; the parent reloads the list and selects it. */
  onSaved: (bankID: string) => Promise<void>
  /** Whether columns are being matched, so nothing is read with the old ones meanwhile. */
  onEditing: (editing: boolean) => void
}) {
  const matching = banksMatching(rows, banks)
  const bank = banks.find((b) => b.id === choice)
  const [start] = useState(() => startingDraft(rows))
  const [draft, setDraft] = useState<LayoutDraft | null>(choice === NEW_BANK ? start.draft : null)
  const [from, setFrom] = useState(start.from)
  const [name, setName] = useState(start.name)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => onEditing(draft !== null), [draft, onEditing])

  const result = draft ? mappingFromRoles(draft.roles, draft.options) : null

  function choose(next: string) {
    setError(null)
    if (next === NEW_BANK) {
      setDraft(start.draft); setFrom(start.from); setName(start.name)
    } else {
      setDraft(null)
    }
    onChoose(next)
  }

  function startFrom(next: string) {
    setFrom(next)
    const preset = BANK_PRESETS.find((p) => p.id === next)
    setDraft(preset ? draftFromMapping(preset.mapping, rows) : draftFromGuess(rows))
    if (preset && !name.trim()) setName(preset.name)
  }

  async function save() {
    if (!result?.ok) return
    setBusy(true); setError(null)
    try {
      const signature = headerSignature(rows, result.mapping.hasHeader)
      let id: string
      if (bank) {
        await updateBank(householdID, bank.id, { mapping: result.mapping, headerSignature: signature })
        id = bank.id
      } else {
        id = await createBank(householdID, { name, headerSignature: signature, mapping: result.mapping, accountID })
      }
      // Only after the list holds the new columns, so nothing is read with the old ones.
      await onSaved(id)
      setDraft(null)
    } catch (e) {
      setError(describeError(e))
    } finally {
      setBusy(false)
    }
  }

  const others = banks.filter((b) => !matching.includes(b))

  return (
    <div className="stack">
      <Field label="Which bank is this file from?">
        <select value={choice} onChange={(e) => choose(e.target.value)} aria-required>
          {choice === '' && <option value="">Choose… (more than one of your banks fits this file)</option>}
          {matching.length > 0 && (
            <optgroup label="Looks like this file">
              {matching.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}
            </optgroup>
          )}
          {others.length > 0 && (
            <optgroup label={matching.length ? 'Your other banks' : 'Your banks'}>
              {others.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}
            </optgroup>
          )}
          <option value={NEW_BANK}>+ Add a new bank</option>
        </select>
      </Field>
      <p className="muted small">
        Banks are saved to your household, so everyone in it can use them.{' '}
        <Link to="/settings/banks">Rename or delete banks</Link>
      </p>

      {bank && !draft && (
        whyNotFit(bank.mapping, rows) === null ? (
          <p>
            Reading this file with <strong>{bank.name}</strong>'s columns.{' '}
            <button className="btn quiet small" onClick={() => setDraft(draftFromMapping(bank.mapping, rows))}>Edit columns</button>
          </p>
        ) : (
          <p className="banner error">
            This file doesn't match <strong>{bank.name}</strong>'s columns: {whyNotFit(bank.mapping, rows)}{' '}
            <button className="btn quiet small" onClick={() => setDraft(draftFromMapping(bank.mapping, rows))}>Fix the columns</button>
          </p>
        )
      )}

      {choice === NEW_BANK && draft && (
        <div className="mapper-options">
          <Field label="Bank name" hint="For example: RCU Chequing, or Scotia Visa.">
            <input value={name} maxLength={80} onChange={(e) => setName(e.target.value)} placeholder="Name this bank" />
          </Field>
          <Field label="Start from">
            <select value={from} onChange={(e) => startFrom(e.target.value)}>
              <option value={GUESS}>Baseline's best guess</option>
              {BANK_PRESETS.map((p) => <option key={p.id} value={p.id}>{presetLabel(p.id, p.name)}</option>)}
            </select>
          </Field>
        </div>
      )}

      {draft && (
        <>
          <p className="muted small">Choose what each column holds. Columns set to Ignore are left out.</p>
          <ColumnMapper rows={rows} draft={draft} currency={currency} onChange={setDraft} />
          <ErrorText message={error} />
          <div className="row gap">
            <button className="btn primary" onClick={save}
              disabled={busy || !result?.ok || (choice === NEW_BANK && !name.trim())}>
              {busy ? 'Saving…' : bank ? 'Save these columns' : 'Save this bank'}
            </button>
            {bank && <button className="btn quiet" onClick={() => setDraft(null)} disabled={busy}>Cancel</button>}
            {choice === NEW_BANK && !name.trim() && <span className="muted small">Name the bank to save it.</span>}
          </div>
        </>
      )}
    </div>
  )
}
