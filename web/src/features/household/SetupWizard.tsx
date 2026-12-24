import { useState } from 'react'
import { Plus, Trash2 } from 'lucide-react'
import { useHousehold } from '../../app/HouseholdContext'
import { ErrorText, Field, useAction } from '../../components/forms'
import { completeSetup } from '../../data/mutations'
import { STARTER_CATEGORIES, currencyCodes, regionCurrency } from '../../domain/catalog'
import { parseAmount, parseSignedAmount, toInput } from '../../domain/money'
import type { AccountKind } from '../../domain/types'
import type { AccountDraft, CategoryDraft } from '../../domain/validation'
import { SymbolBadge } from '../../lib/icons'
import {
  ACCOUNTS_TEMPLATE, CATEGORIES_WITH_AMOUNTS_TEMPLATE, readAccountsFile, readCategoriesWithAmounts, type CategoryWithAmount,
} from '../../import/setupFile'
import { SetupFileImport } from './SetupFileImport'

/** An account being set up. Ones from a file keep their own currency and icon. */
interface AccountRow { name: string; kind: AccountKind; balance: string; owed: boolean; currency?: string; symbol?: string }

const DEFAULT_ACCOUNT: AccountRow = { name: 'Cash', kind: 'cash', balance: '0.00', owed: false }
const isUntouchedDefault = (rows: AccountRow[]) =>
  rows.length === 1 && rows[0].name === DEFAULT_ACCOUNT.name && rows[0].kind === 'cash' && (parseAmount(rows[0].balance || '0') ?? 0) === 0

const nameKey = (name: string) => name.trim().toLowerCase()
const nameSet = (names: string[]) => new Set(names.map(nameKey).filter(Boolean))

const STEPS = ['Currency', 'Accounts', 'Categories', 'Envelopes', 'Done'] as const
const LAST = STEPS.length - 1

/** First-run setup: currency, opening balances, categories and what's in each envelope, all saved together. */
export function SetupWizard() {
  const { household } = useHousehold()
  const { busy, error, setError, run } = useAction()
  const [step, setStep] = useState(0)
  const [currency, setCurrency] = useState(regionCurrency)
  const [accounts, setAccounts] = useState<AccountRow[]>([DEFAULT_ACCOUNT])
  const [picked, setPicked] = useState<Set<string>>(() => new Set(STARTER_CATEGORIES.map((c) => c.name)))
  const [custom, setCustom] = useState<CategoryDraft[]>([])
  const [newName, setNewName] = useState('')
  const [startersCleared, setStartersCleared] = useState(false)
  // What's typed into each envelope, by lower-cased name; empty leaves it unset.
  const [amounts, setAmounts] = useState<Record<string, string>>({})

  const update = (i: number, change: Partial<AccountRow>) => setAccounts(accounts.map((a, j) => (j === i ? { ...a, ...change } : a)))

  // A name ticked in the starter list and also imported is saved once.
  const seen = new Set<string>()
  const categories = [...STARTER_CATEGORIES.filter((c) => picked.has(c.name)), ...custom].filter((c) => {
    const key = nameKey(c.name)
    if (seen.has(key)) return false
    seen.add(key)
    return true
  })
  const envelopes = categories.filter((c) => c.kind !== 'income')
  const filled = envelopes.filter((c) => (amounts[nameKey(c.name)] ?? '').trim() !== '').length

  function finish() {
    const drafts: AccountDraft[] = []
    for (const a of accounts) {
      const minor = parseAmount(a.balance || '0')
      if (minor === null) return setError(`Enter ${a.name || 'each account'}'s balance as an amount, like 250.00.`)
      drafts.push({
        name: a.name, kind: a.kind, openingBalance: a.owed ? -minor : minor, currencyCode: a.currency ?? currency,
        symbolName: a.symbol ?? (a.kind === 'card' ? 'creditcard.fill' : 'banknote.fill'), colorHex: a.kind === 'card' ? '#3C6296' : '#0F5257', sortIndex: 0,
      })
    }
    const startingAmounts = new Map<string, number>()
    for (const c of envelopes) {
      const text = amounts[nameKey(c.name)]?.trim() ?? ''
      if (text === '') continue
      const minor = parseSignedAmount(text)
      if (minor === null) return setError(`Enter ${c.name}'s envelope amount as a number, like 250 or 250.00.`)
      startingAmounts.set(nameKey(c.name), minor)
    }
    run(() => completeSetup(household.id, drafts, categories, startingAmounts))
  }

  return (
    <main className="center">
      <div className="card setup stack">
        <p className="muted small">Step {step + 1} of {STEPS.length} · {STEPS[step]}</p>
        {step === 0 && (
          <>
            <h1>Which currency do you use?</h1>
            <p className="muted">Your accounts start in this currency. You can give an account a different one later; nothing is converted.</p>
            <Field label="Currency">
              <select value={currency} onChange={(e) => setCurrency(e.target.value)}>
                {currencyCodes().map((c) => <option key={c} value={c}>{c}</option>)}
              </select>
            </Field>
          </>
        )}
        {step === 1 && (
          <>
            <h1>Where does your money live?</h1>
            <p className="muted">Add each account with what's in it today. For a card you owe money on, tick "I owe this".</p>
            <SetupFileImport<AccountDraft>
              noun={['account', 'accounts']} templateName="baseline-accounts.csv" template={ACCOUNTS_TEMPLATE}
              read={(rows) => readAccountsFile(rows, { names: nameSet(isUntouchedDefault(accounts) ? [] : accounts.map((a) => a.name)), currency })}
              onRows={(drafts) => {
                const rows = drafts.map((d): AccountRow => ({
                  name: d.name, kind: d.kind, balance: toInput(Math.abs(d.openingBalance)), owed: d.openingBalance < 0,
                  currency: d.currencyCode, symbol: d.symbolName,
                }))
                setAccounts(isUntouchedDefault(accounts) ? rows : [...accounts, ...rows])
              }} />
            {accounts.map((a, i) => (
              <div key={i} className="setup-account">
                <input value={a.name} onChange={(e) => update(i, { name: e.target.value })} placeholder="Account name" aria-label="Account name" maxLength={80} />
                <select value={a.kind} onChange={(e) => update(i, { kind: e.target.value as AccountKind })} aria-label="Type">
                  <option value="cash">Cash or bank</option>
                  <option value="card">Card</option>
                </select>
                <input inputMode="decimal" value={a.balance} onChange={(e) => update(i, { balance: e.target.value })} aria-label="Balance today" />
                <label className="check small"><input type="checkbox" checked={a.owed} onChange={(e) => update(i, { owed: e.target.checked })} /> I owe this</label>
                {accounts.length > 1 && (
                  <button className="icon-btn" onClick={() => setAccounts(accounts.filter((_, j) => j !== i))} aria-label={`Remove ${a.name}`}><Trash2 size={16} /></button>
                )}
              </div>
            ))}
            <button className="btn quiet" onClick={() => setAccounts([...accounts, { name: '', kind: 'card', balance: '0.00', owed: true }])}>
              <Plus size={16} aria-hidden /> Add an account
            </button>
          </>
        )}
        {step === 2 && (
          <>
            <h1>Pick your categories</h1>
            <p className="muted">Untick any you won't use, and add your own. You can change them any time.</p>
            <SetupFileImport<CategoryWithAmount>
              noun={['category', 'categories']} templateName="baseline-categories.csv" template={CATEGORIES_WITH_AMOUNTS_TEMPLATE}
              read={(rows) => readCategoriesWithAmounts(rows, { names: nameSet(custom.map((c) => c.name)), currency, existing: new Map() })}
              onRows={(rows) => {
                const added = rows.flatMap((r) => (r.category ? [r.category] : []))
                setCustom([...custom, ...added.map((d, i) => ({ ...d, sortIndex: 30 + custom.length + i }))])
                const fromFile = rows.flatMap((r) => (r.startingAmount === null ? [] : [[nameKey(r.name), toInput(r.startingAmount)]]))
                if (fromFile.length) setAmounts({ ...amounts, ...Object.fromEntries(fromFile) })
                // Someone bringing their own list usually wants only theirs.
                if (added.length && !startersCleared) { setPicked(new Set()); setStartersCleared(true) }
              }} />
            <p className="muted small">The template's "Starting amount" column fills your envelopes; you'll see them on the next step.</p>
            {startersCleared && (
              <p className="muted small">Baseline's suggested categories were unticked so only yours are used. Tick any you'd like to keep.</p>
            )}
            <div className="category-picks">
              {STARTER_CATEGORIES.map((c) => (
                <label key={c.name} className="check">
                  <input type="checkbox" checked={picked.has(c.name)} onChange={(e) => {
                    const next = new Set(picked)
                    if (e.target.checked) next.add(c.name); else next.delete(c.name)
                    setPicked(next)
                  }} />
                  <SymbolBadge symbol={c.symbolName} color={c.colorHex} size={26} /> {c.name}
                  <span className="muted small">{c.kind === 'income' ? 'income' : ''}</span>
                </label>
              ))}
              {custom.map((c) => (
                <label key={c.name} className="check">
                  <input type="checkbox" checked onChange={() => setCustom(custom.filter((x) => x !== c))} />
                  <SymbolBadge symbol={c.symbolName} color={c.colorHex} size={26} /> {c.name}
                  <span className="muted small">{c.kind === 'income' ? 'income' : c.kind === 'both' ? 'income and spending' : ''}</span>
                </label>
              ))}
            </div>
            <form className="row gap" onSubmit={(e) => {
              e.preventDefault()
              const name = newName.trim()
              if (!name) return
              setCustom([...custom, { name, kind: 'expense', symbolName: 'tag.fill', colorHex: '#2F8E95', sortIndex: 30 + custom.length }])
              setNewName('')
            }}>
              <input value={newName} onChange={(e) => setNewName(e.target.value)} placeholder="Add a spending category" maxLength={80} aria-label="New category name" />
              <button className="btn quiet" disabled={!newName.trim()}>Add</button>
            </form>
            <p className="muted small">"Uncategorized" is always there as a fallback.</p>
          </>
        )}
        {step === 3 && (
          <>
            <h1>What's in each envelope?</h1>
            <p className="muted">
              Type what's set aside for each spending category right now. Spending from tomorrow on comes out of it.
              Leave one empty to fill it later on the Envelopes page. A negative amount means it's overspent.
            </p>
            {envelopes.length === 0
              ? <p className="muted">You haven't picked any spending categories, so there are no envelopes to fill.</p>
              : (
                <div className="list card">
                  {envelopes.map((c) => (
                    <label key={nameKey(c.name)} className="list-row envelope-enter">
                      <SymbolBadge symbol={c.symbolName} color={c.colorHex} size={28} />
                      <span className="grow">{c.name}</span>
                      <span className="muted small">{currency}</span>
                      <input inputMode="decimal" value={amounts[nameKey(c.name)] ?? ''} placeholder="0.00" aria-label={`${c.name} envelope amount`}
                        onChange={(e) => setAmounts({ ...amounts, [nameKey(c.name)]: e.target.value })} />
                    </label>
                  ))}
                </div>
              )}
          </>
        )}
        {step === LAST && (
          <>
            <h1>Ready to go</h1>
            <p>
              {accounts.length} {accounts.length === 1 ? 'account' : 'accounts'} in {currency}, {categories.length} categories
              {filled > 0 && <>, and {filled} {filled === 1 ? 'envelope' : 'envelopes'} filled</>}.
            </p>
            <p className="muted">Everyone in your household will see this ledger, on the web and in the iPhone app.</p>
          </>
        )}
        <ErrorText message={error} />
        <div className="row between">
          <button className="btn quiet" onClick={() => setStep(step - 1)} disabled={step === 0 || busy}>Back</button>
          {step < LAST
            ? <button className="btn primary" onClick={() => setStep(step + 1)}
                disabled={step === 1 && accounts.some((a) => !a.name.trim())}>Next</button>
            : <button className="btn primary" onClick={finish} disabled={busy}>{busy ? 'Saving…' : 'Start using Baseline'}</button>}
        </div>
      </div>
    </main>
  )
}
