import { useMemo, useState } from 'react'
import { Link } from 'react-router'
import { useHousehold } from '../../app/HouseholdContext'
import { Balance, EmptyState, PageHeader } from '../../components/ui'
import { applyFilter, emptyCriteria, groupByDay, type FilterCriteria } from '../../domain/ledger'
import type { TransactionKind } from '../../domain/types'
import { formatDay } from '../../lib/format'
import { TransactionRow } from './TransactionRow'
import { NewEntryButton } from './NewEntryButton'

export function LedgerPage() {
  const { ledger } = useHousehold()
  const [criteria, setCriteria] = useState<FilterCriteria>(emptyCriteria)
  const sections = useMemo(() => groupByDay(applyFilter(criteria, ledger.transactions)), [criteria, ledger.transactions])
  const currency = ledger.accounts[0]?.currencyCode ?? 'USD'

  const setKind = (kind: TransactionKind | '') =>
    setCriteria({ ...criteria, kinds: new Set(kind ? [kind] : []) })
  const setAccount = (id: string) => setCriteria({ ...criteria, accountIDs: new Set(id ? [id] : []) })
  const setCategory = (id: string) => setCriteria({ ...criteria, categoryIDs: new Set(id ? [id] : []) })

  return (
    <>
      <PageHeader title="Ledger" actions={<><Link className="btn quiet" to="/import">Import from bank</Link><NewEntryButton /></>} />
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
      </div>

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
              {s.transactions.map((t) => <TransactionRow key={t.id} transaction={t} />)}
            </div>
          </section>
        ))
      )}
    </>
  )
}
