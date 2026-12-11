import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router'
import { useHousehold } from '../../app/HouseholdContext'
import { ErrorText, Field, useAction } from '../../components/forms'
import { PageHeader } from '../../components/ui'
import { describeError } from '../../data/mutations'
import { loadProfiles, saveImport, saveProfile, type ImportProfile } from '../../data/imports'
import { CSVError, MAX_FILE_BYTES, readCSV } from '../../import/csv'
import type { ImportMapping } from '../../import/mapping'
import { headerSignature, parseRows, type SkippedRow } from '../../import/parse'
import { detectPreset, guessMapping } from '../../import/presets'
import { buildReview, summarise, toImportRows, type ReviewLine } from '../../import/review'
import { BLANK_MAPPING, MappingEditor } from './MappingEditor'
import { ReviewTable } from './ReviewTable'

interface LoadedFile {
  name: string
  rows: string[][]
}

/** Where the column layout came from, in words for the page. */
interface Layout {
  mapping: ImportMapping
  bankName: string
  source: 'saved' | 'built-in' | 'guess' | 'manual'
  profileID?: string
}

function recognise(rows: string[][], profiles: readonly ImportProfile[]): Layout | null {
  const saved = profiles.find((p) => p.headerSignature === headerSignature(rows, p.mapping.hasHeader))
  if (saved) return { mapping: saved.mapping, bankName: saved.name, source: 'saved', profileID: saved.id }
  const preset = detectPreset(rows)
  if (preset) return { mapping: preset.mapping, bankName: preset.name, source: 'built-in' }
  const guess = guessMapping(rows)
  return guess ? { mapping: guess, bankName: '', source: 'guess' } : null
}

/** Imports a bank's CSV file into one account, after a review of every line. */
export function ImportPage() {
  const { household, ledger } = useHousehold()
  const { busy, error, setError, run } = useAction()
  const [profiles, setProfiles] = useState<ImportProfile[] | null>(null)
  const [inputKey, setInputKey] = useState(0)
  const [file, setFile] = useState<LoadedFile | null>(null)
  const [layout, setLayout] = useState<Layout | null>(null)
  const [editingLayout, setEditingLayout] = useState(false)
  const [accountID, setAccountID] = useState('')
  const [review, setReview] = useState<ReviewLine[] | null>(null)
  const [skipped, setSkipped] = useState<SkippedRow[]>([])
  const [done, setDone] = useState<number | null>(null)

  const accounts = ledger.accounts.filter((a) => !a.isArchived)
  const categories = ledger.categories.filter((c) => !c.isArchived && !c.isSystem)
  const account = ledger.accounts.find((a) => a.id === accountID)
  const summary = useMemo(() => (review ? summarise(review) : null), [review])

  useEffect(() => {
    loadProfiles(household.id).then(setProfiles, (e) => setError(describeError(e)))
  }, [household.id, setError])

  async function choose(chosen: File | undefined) {
    setReview(null); setDone(null); setError(null); setFile(null); setLayout(null)
    if (!chosen) return
    if (chosen.size > MAX_FILE_BYTES) return setError('This file is too large. The limit is 5 MB.')
    try {
      const rows = readCSV(await chosen.text())
      if (rows.length === 0) return setError('This file has no lines in it.')
      const found = recognise(rows, profiles ?? [])
      setFile({ name: chosen.name, rows })
      setLayout(found ?? { mapping: BLANK_MAPPING, bankName: '', source: 'manual' })
      setEditingLayout(!found || found.source === 'guess')
      const remembered = profiles?.find((p) => p.id === found?.profileID)?.accountID
      if (remembered && accounts.some((a) => a.id === remembered)) setAccountID(remembered)
    } catch (e) {
      setError(e instanceof CSVError ? e.message : "This file couldn't be read as a CSV file.")
    }
  }

  async function readLines() {
    if (!file || !layout || !account) return
    const result = await parseRows(file.rows, layout.mapping)
    if (result.lines.length === 0) {
      return setError('No lines could be read with these columns. Check which column holds the date and the amount.')
    }
    const existing = new Set(ledger.transactions
      .filter((t) => t.accountID === account.id && t.importFingerprint)
      .map((t) => t.importFingerprint as string))
    setSkipped(result.skipped)
    setReview(buildReview(result.lines, existing))
    setError(null)
  }

  async function save() {
    if (!review || !account || !layout || !file) return
    const uncategorizedID = ledger.categories.find((c) => c.isSystem)?.id ?? null
    const rows = toImportRows(review, {
      householdID: household.id, accountID: account.id, currencyCode: account.currencyCode, uncategorizedID,
    })
    let saved = 0
    await run(async () => {
      saved = await saveImport(rows)
      // Remembering the layout is a convenience: failing to save it must not
      // report an import that succeeded as an error.
      try {
        await saveProfile(household.id, {
          id: layout.profileID, name: layout.bankName || file.name.replace(/\.csv$/i, ''),
          headerSignature: headerSignature(file.rows, layout.mapping.hasHeader), mapping: layout.mapping, accountID: account.id,
        })
        setProfiles(await loadProfiles(household.id))
      } catch {
        // The next file from this bank will simply be recognised again.
      }
    }, () => { setDone(saved); setReview(null); setFile(null); setLayout(null); setInputKey((k) => k + 1) })
  }

  return (
    <>
      <PageHeader title="Import from your bank" />
      {done !== null && (
        <p className="banner" role="status">
          Imported {done} {done === 1 ? 'line' : 'lines'} into {account?.name}. They are not reconciled yet.{' '}
          <Link to="/ledger">See them in the ledger</Link>.
        </p>
      )}
      <ErrorText message={error} />

      <section className="card stack">
        <div className="row" style={{ gap: 12, flexWrap: 'wrap', alignItems: 'flex-end' }}>
          <Field label="CSV file from your bank" hint="Read on this computer. Only the lines you import are saved.">
            <input key={inputKey} type="file" accept=".csv,text/csv" disabled={profiles === null}
              onChange={(e) => choose(e.target.files?.[0])} />
          </Field>
          <Field label="Into account">
            <select value={accountID} onChange={(e) => { setAccountID(e.target.value); setReview(null) }} aria-required>
              <option value="">Choose…</option>
              {accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
            </select>
          </Field>
        </div>

        <p className="muted small">
          A line counts as already imported when this account has one with the same date, amount and description.
          Two identical lines on the same day are told apart only within one file.
        </p>
        {file && layout && (
          <>
            <p>
              <strong>{file.name}</strong>: {file.rows.length} rows.{' '}
              {layout.source === 'saved' && <>Read with your saved layout for <strong>{layout.bankName}</strong>.</>}
              {layout.source === 'built-in' && <>Recognised as <strong>{layout.bankName}</strong>.</>}
              {layout.source === 'guess' && <>Baseline doesn't know this bank. Check the columns below.</>}
              {layout.source === 'manual' && <>Tell Baseline which column holds what.</>}
              {!editingLayout && <> <button className="btn quiet small" onClick={() => setEditingLayout(true)}>Change columns</button></>}
            </p>
            {editingLayout && (
              <>
                <MappingEditor rows={file.rows} mapping={layout.mapping}
                  onChange={(mapping) => { setLayout({ ...layout, mapping, source: layout.source === 'saved' ? 'saved' : 'manual' }); setReview(null) }} />
                <Field label="Name this layout" hint="Saved so the next file from this bank needs no setup.">
                  <input value={layout.bankName} maxLength={80} placeholder="e.g. Credit union chequing"
                    onChange={(e) => setLayout({ ...layout, bankName: e.target.value })} />
                </Field>
              </>
            )}
            {!review && (
              <div>
                <button className="btn primary" onClick={readLines} disabled={!account}>
                  {account ? 'Review the lines' : 'Choose an account first'}
                </button>
              </div>
            )}
          </>
        )}
      </section>

      {review && summary && account && (
        <section className="section stack">
          {skipped.length > 0 && (
            <details className="banner">
              <summary>{skipped.length} {skipped.length === 1 ? 'row was' : 'rows were'} not read</summary>
              <ul>{skipped.slice(0, 50).map((s) => <li key={s.row}>Row {s.row}: {s.reason}</li>)}</ul>
            </details>
          )}
          <ReviewTable rows={review} onChange={setReview} categories={categories} currency={account.currencyCode} />
          <div className="toolbar card">
            <span>
              {summary.toImport} to import
              {summary.transfers > 0 && <>, {summary.transfers} as transfers</>}
              {summary.duplicates > 0 && <>, {summary.duplicates} already imported</>}
              {summary.leftOut > 0 && <>, {summary.leftOut} left out</>}.
              {summary.uncategorized > 0 && (
                <span className="muted"> {summary.uncategorized} with no category will be saved as Uncategorized.</span>
              )}
            </span>
            <button className="btn primary" onClick={save} disabled={busy || summary.toImport === 0}>
              {busy ? 'Importing…' : `Import ${summary.toImport} ${summary.toImport === 1 ? 'line' : 'lines'}`}
            </button>
          </div>
        </section>
      )}
    </>
  )
}
