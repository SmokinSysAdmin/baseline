import { useMemo, useState } from 'react'
import { Link, useSearchParams } from 'react-router'
import { useHousehold } from '../../app/HouseholdContext'
import { ErrorText, useAction } from '../../components/forms'
import { Balance, EmptyState, PageHeader } from '../../components/ui'
import { setReconciled } from '../../data/mutations'
import { applyFilter, emptyCriteria, groupByDay, type FilterCriteria } from '../../domain/ledger'
import type { TransactionKind } from '../../domain/types'
import { formatDay } from '../../lib/format'
import { TransactionRow } from './TransactionRow'
import { NewEntryButton } from './NewEntryButton'

type ReconciledFilter = '' | 'yes' | 'no'

export function LedgerPage() {
  const { household, ledger } = useHousehold()
  const [params, setParams] = useSearchParams()
  const reconciled = (['yes', 'no'].includes(params.get('reconciled') ?? '') ? params.get('reconciled') : '') as ReconciledFilter
  const [criteria, setCriteria] = useState<FilterCriteria>(emptyCriteria)
  const visible = useMemo(() => applyFilter(criteria, ledger.transactions)
    .filter((t) => reconciled === '' || t.isReconciled === (reconciled === 'yes')), [criteria, ledger.transactions, reconciled])
  const sections = useMemo(() => groupByDay(visible), [visible])
  const currency = ledger.accounts[0]?.currencyCode ?? 'USD'
  const [selecting, setSelecting] = useState(false)
  const [selected, setSelected] = useState<Set<string>>(new Set())
  const [anchor, setAnchor] = useState<string | null>(null)
  const { busy, error, run } = useAction()

  const setReconciledFilter = (value: ReconciledFilter) => {
    const next = new URLSearchParams(params)
    if (value) next.set('reconciled', value); else next.delete('reconciled')
    setParams(next, { replace: true })
  }

  // Only ticked lines still on screen count, so a filter can't hide what gets marked.
  const visibleIDs = useMemo(() => visible.map((t) => t.id), [visible])
  const ticked = visibleIDs.filter((id) => selected.has(id))

  function toggle(id: string, shiftKey: boolean) {
    const next = new Set(ticked)
    const from = anchor ? visibleIDs.indexOf(anchor) : -1
    if (shiftKey && from >= 0) {
      const to = visibleIDs.indexOf(id)
      const [a, b] = from < to ? [from, to] : [to, from]
      // A range takes the state of the line it starts from.
      const value = next.has(anchor!)
      visibleIDs.slice(a, b + 1).forEach((x) => (value ? next.add(x) : next.delete(x)))
    } else if (next.has(id)) next.delete(id)
    else next.add(id)
    setSelected(next)
    setAnchor(id)
  }

  function mark(value: boolean) {
    run(() => setReconciled(household.id, ticked, value), () => setSelected(new Set()))
  }

  const stopSelecting = () => { setSelecting(false); setSelected(new Set()); setAnchor(null) }

  const setKind = (kind: TransactionKind | '') =>
    setCriteria({ ...criteria, kinds: new Set(kind ? [kind] : []) })
  const setAccount = (id: string) => setCriteria({ ...criteria, accountIDs: new Set(id ? [id] : []) })
  const setCategory = (id: string) => setCriteria({ ...criteria, categoryIDs: new Set(id ? [id] : []) })

  return (
    <>
      <PageHeader title="Ledger" actions={<>
        <button className="btn quiet" onClick={() => (selecting ? stopSelecting() : setSelecting(true))}>
          {selecting ? 'Done reconciling' : 'Reconcile'}
        </button>
        <Link className="btn quiet" to="/import">Import from bank</Link><NewEntryButton />
      </>} />
      <div className="filters">
        <input
          type="search" placeholder="Search payee or note" aria-label="Search payee or note"
          value={criteria.searchText} onChange={(e) => setCriteria({ ...criteria, searchText: e.target.value })}
        />
        <select aria-label="Kind" value={[...criteria.kinds][0] ?? ''} onChange={(e) => setKind(e.target.value as TransactionKind | '')}>
          <option value="">Income and expenses</option>
          <option value="expense">Expenses</option>
          <option value="income">Income</option>
        </select>
        <select aria-label="Account" value={[...criteria.accountIDs][0] ?? ''} onChange={(e) => setAccount(e.target.value)}>
          <option value="">All accounts</option>
          {ledger.accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
        </select>
        <select aria-label="Category" value={[...criteria.categoryIDs][0] ?? ''} onChange={(e) => setCategory(e.target.value)}>
          <option value="">All categories</option>
          {ledger.categories.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
        </select>
        <select aria-label="Reconciled" value={reconciled} onChange={(e) => setReconciledFilter(e.target.value as ReconciledFilter)}>
          <option value="">Reconciled or not</option>
          <option value="no">Not reconciled</option>
          <option value="yes">Reconciled</option>
        </select>
      </div>
      {selecting && (
        <div className="toolbar card reconcile-bar">
          <span>
            {ticked.length} selected.{' '}
            <button className="btn link" onClick={() => setSelected(new Set(visible.map((t) => t.id)))}>Select all {visible.length} shown</button>
            {ticked.length > 0 && <> · <button className="btn link" onClick={() => setSelected(new Set())}>Clear</button></>}
            <span className="muted small"> Shift-click to tick a range. Envelopes only count reconciled lines.</span>
          </span>
          <span className="row gap">
            <button className="btn quiet" onClick={() => mark(false)} disabled={busy || ticked.length === 0}>Mark not reconciled</button>
            <button className="btn primary" onClick={() => mark(true)} disabled={busy || ticked.length === 0}>
              {busy ? 'Saving…' : 'Mark reconciled'}
            </button>
          </span>
        </div>
      )}
      <ErrorText message={error} />

      {sections.length === 0 ? (
        ledger.transactions.length === 0
          ? <EmptyState title="Nothing recorded yet" text="Entries you add land here, newest first, with each day's net beside the date." />
          : <EmptyState title="No matches" text="Nothing matches these filters." />
      ) : (
        sections.map((s) => (
          <section key={s.day.getTime()} className="day">
            <div className="day-head">
              <h2>{formatDay(s.day)}</h2>
              <Balance value={s.net} currency={currency} className="small" />
            </div>
            <div className="list card">
              {s.transactions.map((t) => (
                <TransactionRow key={t.id} transaction={t}
                  selection={selecting ? { checked: selected.has(t.id), onToggle: (shift) => toggle(t.id, shift) } : undefined} />
              ))}
            </div>
          </section>
        ))
      )}
    </>
  )
}
