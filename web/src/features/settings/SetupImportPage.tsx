import { useState, type ReactNode } from 'react'
import { Link } from 'react-router'
import { useHousehold } from '../../app/HouseholdContext'
import { ErrorText, Field, useAction } from '../../components/forms'
import { PageHeader, Section } from '../../components/ui'
import { regionCurrency } from '../../domain/catalog'
import { formatSigned } from '../../domain/money'
import type { AccountDraft, CategoryDraft } from '../../domain/validation'
import { importAccountsAndCategories } from '../../data/mutations'
import { CSVError, MAX_FILE_BYTES, readCSV } from '../../import/csv'
import {
  ACCOUNTS_TEMPLATE, CATEGORIES_TEMPLATE, readAccountsFile, readCategoriesFile,
  type SetupContext, type SetupFileResult, type SetupRow,
} from '../../import/setupFile'

const STATUS: Record<SetupRow<unknown>['status'], string> = {
  new: 'Will be added',
  exists: 'Already in Baseline — skipped',
  repeat: 'Repeated in this file — skipped',
  error: '',
}
const KIND_WORDS: Record<string, string> = { cash: 'Bank or cash', card: 'Card', expense: 'Spending', income: 'Income', both: 'Both' }

function download(name: string, text: string) {
  const url = URL.createObjectURL(new Blob([text], { type: 'text/csv;charset=utf-8' }))
  const a = document.createElement('a')
  a.href = url
  a.download = name
  a.click()
  setTimeout(() => URL.revokeObjectURL(url), 1000)
}

const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`

/** Adds many accounts or categories from a filled-in template, to move over from a spreadsheet. */
export function SetupImportPage() {
  const { ledger } = useHousehold()
  const currency = ledger.accounts[0]?.currencyCode ?? regionCurrency()
  const accountsContext: SetupContext = { names: new Set(ledger.accounts.map((a) => a.name.trim().toLowerCase())), currency }
  const categoriesContext: SetupContext = { names: new Set(ledger.categories.map((c) => c.name.trim().toLowerCase())), currency }

  return (
    <>
      <PageHeader title="Import accounts & categories" actions={<Link to="/settings" className="btn quiet">Back</Link>} />
      <p className="muted">
        Moving over from a spreadsheet? Download a template, fill it in (in Excel or Google Sheets), save it as CSV, and
        choose it here. You'll see every row before anything is added. Names you already have are skipped, so importing
        the same file twice adds nothing.
      </p>
      <SetupSection<AccountDraft>
        title="Accounts" noun={['account', 'accounts']} templateName="baseline-accounts.csv" template={ACCOUNTS_TEMPLATE}
        hint="Type is Bank, Card or Cash. For a card, enter what you owe as a negative number. Currency is optional."
        read={(rows) => readAccountsFile(rows, accountsContext)}
        detail={(d) => <>{KIND_WORDS[d.kind]} · <span className="amount">{formatSigned(d.openingBalance, d.currencyCode)}</span></>}
        save={(h, drafts) => importAccountsAndCategories(h, drafts, []).then((r) => r.accounts)} />
      <SetupSection<CategoryDraft>
        title="Categories" noun={['category', 'categories']} templateName="baseline-categories.csv" template={CATEGORIES_TEMPLATE}
        hint="Type is Spending, Income or Both. You can change each category's icon and colour afterwards."
        read={(rows) => readCategoriesFile(rows, categoriesContext)}
        detail={(d) => <>{KIND_WORDS[d.kind]}</>}
        save={(h, drafts) => importAccountsAndCategories(h, [], drafts).then((r) => r.categories)} />
    </>
  )
}

function SetupSection<Draft>({ title, noun, templateName, template, hint, read, detail, save }: {
  title: string
  noun: [string, string]
  templateName: string
  template: string
  hint: string
  read: (rows: string[][]) => SetupFileResult<Draft>
  detail: (draft: Draft) => ReactNode
  save: (householdID: string, drafts: Draft[]) => Promise<number>
}) {
  const { household } = useHousehold()
  const { busy, error, setError, run } = useAction()
  const [inputKey, setInputKey] = useState(0)
  const [rows, setRows] = useState<SetupRow<Draft>[] | null>(null)
  const [added, setAdded] = useState<number | null>(null)
  const fresh = rows?.flatMap((r) => (r.status === 'new' && r.draft ? [r.draft] : [])) ?? []
  const problems = rows?.filter((r) => r.status === 'error').length ?? 0

  async function choose(file: File | undefined) {
    setRows(null); setAdded(null); setError(null)
    if (!file) return
    if (file.size > MAX_FILE_BYTES) return setError('This file is too large. The limit is 5 MB.')
    try {
      const result = read(readCSV(await file.text()))
      if (!result.ok) return setError(result.message)
      setRows(result.rows)
    } catch (e) {
      setError(e instanceof CSVError ? e.message : "This file couldn't be read as a CSV file.")
    }
  }

  async function importRows() {
    let count = 0
    await run(async () => { count = await save(household.id, fresh) },
      () => { setAdded(count); setRows(null); setInputKey((k) => k + 1) })
  }

  return (
    <Section title={title}>
      <div className="card stack">
        <div className="row gap" style={{ flexWrap: 'wrap', alignItems: 'flex-end' }}>
          <button className="btn quiet" onClick={() => download(templateName, template)}>Download the {noun[1]} template</button>
          <Field label={`Your ${noun[1]} file (CSV)`} hint={hint}>
            <input key={inputKey} type="file" accept=".csv,text/csv" onChange={(e) => choose(e.target.files?.[0])} />
          </Field>
        </div>
        {added !== null && <p className="banner" role="status">Added {plural(added, noun[0], noun[1])}.</p>}
        <ErrorText message={error} />
        {rows && (
          <>
            <table className="mapper-preview">
              <thead><tr><th className="small muted">Row</th><th className="small muted">Name</th><th /><th /></tr></thead>
              <tbody>
                {rows.map((r) => (
                  <tr key={r.row}>
                    <td className="muted">{r.row}</td>
                    <td>{r.name || <span className="muted">(no name)</span>}</td>
                    <td className="muted small">{r.draft && detail(r.draft)}</td>
                    <td className={`small status-${r.status}`}>{r.status === 'error' ? r.problems.join(' ') : STATUS[r.status]}</td>
                  </tr>
                ))}
              </tbody>
            </table>
            <div className="toolbar">
              <span>
                {plural(fresh.length, noun[0], noun[1])} to add.
                {problems > 0 && <span className="negative-text"> {plural(problems, 'row has', 'rows have')} a problem and will be left out — fix the file and choose it again to include {problems === 1 ? 'it' : 'them'}.</span>}
              </span>
              <button className="btn primary" onClick={importRows} disabled={busy || fresh.length === 0}>
                {busy ? 'Adding…' : `Add ${plural(fresh.length, noun[0], noun[1])}`}
              </button>
            </div>
          </>
        )}
      </div>
    </Section>
  )
}
