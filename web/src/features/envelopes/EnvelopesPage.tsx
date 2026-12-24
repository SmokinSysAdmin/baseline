import { useMemo, useState } from 'react'
import { Link } from 'react-router'
import { useHousehold } from '../../app/HouseholdContext'
import { ErrorText, useAction } from '../../components/forms'
import { Balance, EmptyState, PageHeader } from '../../components/ui'
import { ledgerCurrency, totalsByCurrency } from '../../domain/calculators'
import { envelopeList, localDay, type Envelope } from '../../domain/envelopes'
import { formatSigned, parseSignedAmount, toInput } from '../../domain/money'
import { setEnvelopeAmounts } from '../../data/mutations'
import { SymbolBadge } from '../../lib/icons'
import { EnvelopeDialog, EnvelopeHistory, type DialogMode } from './EnvelopeDialogs'
import { LeftToAssign } from './LeftToAssign'

const dayLabel = (day: string) =>
  new Date(`${day}T12:00:00`).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })

function envelopeSummary(e: Envelope, currency: string): string {
  const parts = [
    e.spent ? `${formatSigned(e.spent, currency)} spent` : null,
    e.added ? `${formatSigned(Math.abs(e.added), currency)} ${e.added > 0 ? 'added' : 'taken out'}` : null,
    e.refunded ? `${formatSigned(e.refunded, currency)} refunded` : null,
  ].filter(Boolean)
  return `Since ${dayLabel(e.asOf!)}: ${parts.length ? parts.join(', ') : 'no changes'}`
}

/** Each spending category's envelope: what there is to spend in it right now. */
export function EnvelopesPage() {
  const { ledger } = useHousehold()
  const list = useMemo(
    () => envelopeList(ledger.categories, ledger.envelopeEntries, ledger.transactions),
    [ledger.categories, ledger.envelopeEntries, ledger.transactions],
  )
  const currency = ledgerCurrency(ledger.accounts)
  const unreconciled = ledger.transactions.filter((t) => !t.isReconciled).length
  const netWorth = useMemo(
    () => totalsByCurrency(ledger.accounts, ledger.transactions).get(currency) ?? 0,
    [ledger.accounts, ledger.transactions, currency],
  )
  const [entering, setEntering] = useState(false)
  const [dialog, setDialog] = useState<{ mode: DialogMode; envelope: Envelope } | null>(null)
  const [open, setOpen] = useState<string | null>(null)

  if (list.envelopes.length === 0) {
    return (
      <>
        <PageHeader title="Envelopes" />
        <EmptyState title="No spending categories yet" text="Each spending category is an envelope. Add categories in Settings." />
      </>
    )
  }

  return (
    <>
      <PageHeader title="Envelopes" actions={
        !entering && <button className="btn primary" onClick={() => setEntering(true)}>Enter amounts</button>
      } />
      <section className="card hero">
        <span className="muted small">To spend right now, across your envelopes</span>
        <Balance value={list.total} currency={currency} className="big" />
        <span className="muted small">
          Money stays in an envelope from month to month. Spending comes out once its line is reconciled.
          {unreconciled > 0 && <> <Link to="/ledger?reconciled=no">{unreconciled} {unreconciled === 1 ? 'line is' : 'lines are'} waiting to be reconciled</Link>.</>}
        </span>
        <LeftToAssign netWorth={netWorth} envelopes={list.envelopes} currency={currency} detailed />
      </section>

      {entering ? (
        <EnterAmounts envelopes={list.envelopes} currency={currency} onDone={() => setEntering(false)} />
      ) : (
        <div className="list card section">
          {list.envelopes.map((e) => (
            <div key={e.category.id}>
              <div className="list-row envelope-row">
                <SymbolBadge symbol={e.category.symbolName} color={e.category.colorHex} />
                <button className="grow link-like" onClick={() => setOpen(open === e.category.id ? null : e.category.id)}
                  aria-expanded={open === e.category.id}>
                  <div>{e.category.name}</div>
                  <div className="muted small">
                    {e.available === null
                      ? 'No amount yet'
                      : envelopeSummary(e, currency)}
                  </div>
                </button>
                {e.available === null
                  ? <span className="muted">—</span>
                  : <Balance value={e.available} currency={currency} className="envelope-amount" />}
                <div className="row envelope-actions">
                  {e.available === null ? (
                    <button className="btn quiet small" onClick={() => setDialog({ mode: 'set', envelope: e })}>Set amount</button>
                  ) : (
                    <>
                      <button className="btn quiet small" onClick={() => setDialog({ mode: 'add', envelope: e })}>Add</button>
                      <button className="btn quiet small" onClick={() => setDialog({ mode: 'remove', envelope: e })}>Take out</button>
                      <button className="btn quiet small" onClick={() => setDialog({ mode: 'move', envelope: e })}>Move</button>
                    </>
                  )}
                </div>
              </div>
              {open === e.category.id && (
                <EnvelopeHistory envelope={e} envelopes={list.envelopes} currency={currency}
                  onSet={() => setDialog({ mode: 'set', envelope: e })} />
              )}
            </div>
          ))}
        </div>
      )}
      {dialog && (
        <EnvelopeDialog mode={dialog.mode} envelope={dialog.envelope} envelopes={list.envelopes} currency={currency}
          onClose={() => setDialog(null)} />
      )}
    </>
  )
}

/** Type what is in every envelope today, in one go. */
function EnterAmounts({ envelopes, currency, onDone }: { envelopes: Envelope[]; currency: string; onDone: () => void }) {
  const { household } = useHousehold()
  const { busy, error, setError, run } = useAction()
  // What each box showed when the form opened. Only boxes changed from that
  // are saved, so a balance that moved meanwhile (a line reconciled, another
  // device) is never overwritten with the figure shown earlier.
  const [initial] = useState<Record<string, string>>(() =>
    Object.fromEntries(envelopes.map((e) => [e.category.id, e.available === null ? '' : toInput(e.available)])))
  const [values, setValues] = useState(initial)

  function save() {
    const changes: { categoryID: string; amount: number }[] = []
    for (const e of envelopes) {
      const text = values[e.category.id]?.trim() ?? ''
      if (text === '' || text === initial[e.category.id]) continue
      const amount = parseSignedAmount(text)
      if (amount === null) return setError(`Enter ${e.category.name}'s amount as a number, like 250 or 250.00.`)
      changes.push({ categoryID: e.category.id, amount })
    }
    if (changes.length === 0) return onDone()
    run(() => setEnvelopeAmounts(household.id, changes, localDay(new Date())), onDone)
  }

  return (
    <section className="section stack">
      <p className="muted">
        Type what's in each envelope right now. Spending dated after today comes out of these amounts; spending dated
        today or earlier is treated as already accounted for. Leave an envelope empty to skip it. A negative amount means it's overspent.
      </p>
      <div className="list card">
        {envelopes.map((e) => (
          <label key={e.category.id} className="list-row envelope-enter">
            <SymbolBadge symbol={e.category.symbolName} color={e.category.colorHex} size={28} />
            <span className="grow">{e.category.name}</span>
            <span className="muted small">{currency}</span>
            <input inputMode="decimal" value={values[e.category.id] ?? ''} placeholder="0.00" aria-label={`${e.category.name} amount`}
              onChange={(ev) => setValues({ ...values, [e.category.id]: ev.target.value })} />
          </label>
        ))}
      </div>
      <ErrorText message={error} />
      <div className="row gap">
        <button className="btn primary" onClick={save} disabled={busy}>{busy ? 'Saving…' : 'Save amounts'}</button>
        <button className="btn quiet" onClick={onDone} disabled={busy}>Cancel</button>
      </div>
    </section>
  )
}
