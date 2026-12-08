import { useState } from 'react'
import { Plus, Trash2 } from 'lucide-react'
import { useHousehold } from '../../app/HouseholdContext'
import { ErrorText, Field, useAction } from '../../components/forms'
import { completeSetup } from '../../data/mutations'
import { STARTER_CATEGORIES, currencyCodes, regionCurrency } from '../../domain/catalog'
import { parseAmount } from '../../domain/money'
import type { AccountKind } from '../../domain/types'
import type { AccountDraft, CategoryDraft } from '../../domain/validation'
import { SymbolBadge } from '../../lib/icons'

interface AccountRow { name: string; kind: AccountKind; balance: string; owed: boolean }

const STEPS = ['Currency', 'Accounts', 'Categories', 'Done'] as const

/** First-run setup, as on the phone: currency, opening balances, categories, all saved together. */
export function SetupWizard() {
  const { household } = useHousehold()
  const { busy, error, setError, run } = useAction()
  const [step, setStep] = useState(0)
  const [currency, setCurrency] = useState(regionCurrency)
  const [accounts, setAccounts] = useState<AccountRow[]>([{ name: 'Cash', kind: 'cash', balance: '0.00', owed: false }])
  const [picked, setPicked] = useState<Set<string>>(() => new Set(STARTER_CATEGORIES.map((c) => c.name)))
  const [custom, setCustom] = useState<CategoryDraft[]>([])
  const [newName, setNewName] = useState('')

  const update = (i: number, change: Partial<AccountRow>) => setAccounts(accounts.map((a, j) => (j === i ? { ...a, ...change } : a)))

  function finish() {
    const drafts: AccountDraft[] = []
    for (const a of accounts) {
      const minor = parseAmount(a.balance || '0')
      if (minor === null) return setError(`Enter ${a.name || 'each account'}'s balance as an amount, like 250.00.`)
      drafts.push({
        name: a.name, kind: a.kind, openingBalance: a.owed ? -minor : minor, currencyCode: currency,
        symbolName: a.kind === 'card' ? 'creditcard.fill' : 'banknote.fill', colorHex: a.kind === 'card' ? '#3C6296' : '#0F5257', sortIndex: 0,
      })
    }
    const categories = [...STARTER_CATEGORIES.filter((c) => picked.has(c.name)), ...custom]
    run(() => completeSetup(household.id, drafts, categories))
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
            <h1>Ready to go</h1>
            <p>{accounts.length} {accounts.length === 1 ? 'account' : 'accounts'} in {currency}, and {picked.size + custom.length} categories.</p>
            <p className="muted">Everyone in your household will see this ledger, on the web and in the iPhone app.</p>
          </>
        )}
        <ErrorText message={error} />
        <div className="row between">
          <button className="btn quiet" onClick={() => setStep(step - 1)} disabled={step === 0 || busy}>Back</button>
          {step < 3
            ? <button className="btn primary" onClick={() => setStep(step + 1)}
                disabled={step === 1 && accounts.some((a) => !a.name.trim())}>Next</button>
            : <button className="btn primary" onClick={finish} disabled={busy}>{busy ? 'Saving…' : 'Start using Baseline'}</button>}
        </div>
      </div>
    </main>
  )
}
