import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router'
import { useHousehold } from '../../app/HouseholdContext'
import { ErrorText, Field, useAction } from '../../components/forms'
import { PageHeader } from '../../components/ui'
import { describeError } from '../../data/mutations'
import { loadProfiles, saveImport, updateBank, type ImportProfile } from '../../data/imports'
import { CSVError, MAX_FILE_BYTES, readCSV } from '../../import/csv'
import { parseRows, type SkippedRow } from '../../import/parse'
import { buildReview, summarise, toImportRows, type ReviewLine } from '../../import/review'
import { banksMatching, layoutFits, NEW_BANK } from '../../import/banks'
import { BankStep } from './BankStep'
import { ReviewTable } from './ReviewTable'

interface LoadedFile {
  name: string
  rows: string[][]
}

/** Imports a bank's CSV file into one account, after a review of every line. */
export function ImportPage() {
  const { household, ledger } = useHousehold()
  const { busy, error, setError, run } = useAction()
  const [profiles, setProfiles] = useState<ImportProfile[] | null>(null)
  const [inputKey, setInputKey] = useState(0)
  const [file, setFile] = useState<LoadedFile | null>(null)
  const [bankChoice, setBankChoice] = useState('')
  const [matching, setMatching] = useState(false)
  const [accountID, setAccountID] = useState('')
  const [review, setReview] = useState<ReviewLine[] | null>(null)
  const [skipped, setSkipped] = useState<SkippedRow[]>([])
  const [done, setDone] = useState<number | null>(null)

  const accounts = ledger.accounts.filter((a) => !a.isArchived)
  const categories = ledger.categories.filter((c) => !c.isArchived && !c.isSystem)
  const account = ledger.accounts.find((a) => a.id === accountID)
  const bank = profiles?.find((b) => b.id === bankChoice)
  const currency = account?.currencyCode ?? accounts[0]?.currencyCode ?? 'USD'
  const summary = useMemo(() => (review ? summarise(review) : null), [review])

  useEffect(() => {
    loadProfiles(household.id).then(setProfiles, (e) => setError(describeError(e)))
  }, [household.id, setError])

  function remember(chosen: ImportProfile | undefined) {
    const remembered = chosen?.accountID
    if (remembered && accounts.some((a) => a.id === remembered)) setAccountID(remembered)
  }

  async function choose(chosen: File | undefined) {
    setReview(null); setDone(null); setError(null); setFile(null); setBankChoice('')
    if (!chosen) return
    if (chosen.size > MAX_FILE_BYTES) return setError('This file is too large. The limit is 5 MB.')
    try {
      const rows = readCSV(await chosen.text())
      if (rows.length === 0) return setError('This file has no lines in it.')
      // Pick the bank only when exactly one saved bank reads this file. Files
      // without column names are told apart only by their column count, so
      // two banks can match; then the person chooses.
      const fitting = banksMatching(rows, profiles ?? []).filter((b) => layoutFits(b.mapping, rows))
      setFile({ name: chosen.name, rows })
      setBankChoice(fitting.length === 1 ? fitting[0].id : fitting.length === 0 ? NEW_BANK : '')
      if (fitting.length === 1 && !accountID) remember(fitting[0])
    } catch (e) {
      setError(e instanceof CSVError ? e.message : "This file couldn't be read as a CSV file.")
    }
  }

  async function bankSaved(id: string) {
    const fresh = await loadProfiles(household.id)
    setProfiles(fresh)
    setBankChoice(id)
    setReview(null)
  }

  async function readLines() {
    if (!file || !bank || !account) return
    const result = await parseRows(file.rows, bank.mapping)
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
    if (!review || !account || !bank) return
    const uncategorizedID = ledger.categories.find((c) => c.isSystem)?.id ?? null
    const rows = toImportRows(review, {
      householdID: household.id, accountID: account.id, currencyCode: account.currencyCode, uncategorizedID,
    })
    let saved = 0
    await run(async () => {
      saved = await saveImport(rows)
      // Offering this account next time is a convenience: failing to save it
      // must not report an import that succeeded as an error.
      if (bank.accountID !== account.id) {
        try {
          await updateBank(household.id, bank.id, { accountID: account.id })
          setProfiles(await loadProfiles(household.id))
        } catch {
          // The account is simply not pre-selected next time.
        }
      }
    }, () => { setDone(saved); setReview(null); setFile(null); setBankChoice(''); setInputKey((k) => k + 1) })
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
        {file && profiles && (
          <>
            <p><strong>{file.name}</strong>: {file.rows.length} rows.</p>
            <BankStep key={`${inputKey}-${file.name}`} householdID={household.id} rows={file.rows} banks={profiles}
              choice={bankChoice} accountID={account?.id ?? null} currency={currency}
              onChoose={(next) => {
                setBankChoice(next); setReview(null)
                if (!accountID) remember(profiles.find((b) => b.id === next))
              }}
              onSaved={bankSaved} onEditing={setMatching} />
            {!review && !matching && bank && layoutFits(bank.mapping, file.rows) && (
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
