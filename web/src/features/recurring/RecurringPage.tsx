import { useState } from 'react'
import { Link } from 'react-router'
import { Plus } from 'lucide-react'
import { useHousehold } from '../../app/HouseholdContext'
import { Amount, EmptyState, PageHeader, Section } from '../../components/ui'
import { ErrorText, useAction } from '../../components/forms'
import { postDue } from '../../data/mutations'
import { UNCATEGORIZED, type RecurringRule } from '../../domain/types'
import { formatDate } from '../../lib/format'
import { RecurringEditor } from './RecurringEditor'

const CADENCE = { weekly: 'Weekly', biweekly: 'Every 2 weeks', monthly: 'Monthly', yearly: 'Yearly' } as const

export function RecurringPage() {
  const { household, ledger } = useHousehold()
  const [editing, setEditing] = useState<RecurringRule | 'new' | null>(null)
  const post = useAction()
  const [now] = useState(() => new Date())
  const active = ledger.rules.filter((r) => r.isActive)
  const paused = ledger.rules.filter((r) => !r.isActive)
  const categoryName = (r: RecurringRule) => ledger.categories.find((c) => c.id === r.categoryID)?.name ?? UNCATEGORIZED.name
  const currencyFor = (r: RecurringRule) => ledger.accounts.find((a) => a.id === r.accountID)?.currencyCode ?? 'USD'

  const row = (r: RecurringRule) => {
    const due = r.isActive && r.nextDueDate <= now
    return (
      <div key={r.id} className="list-row">
        <button className="grow plain text-left" onClick={() => setEditing(r)}>
          <div>{r.name}</div>
          <div className="muted small">
            {CADENCE[r.cadence]} · {categoryName(r)} · {r.autoPost ? 'Posts itself' : 'You post it'}
            {r.isActive && <> · next {formatDate(r.nextDueDate)}</>}
          </div>
        </button>
        {due && !r.autoPost && (
          <button className="btn quiet small" disabled={post.busy}
            onClick={() => post.run(() => postDue(household.id, ledger, r.id))}>Post now</button>
        )}
        <Amount value={r.amount} kind={r.kind} currency={currencyFor(r)} />
      </div>
    )
  }

  return (
    <>
      <PageHeader
        title="Recurring"
        actions={<>
          <Link to="/settings" className="btn quiet">Back</Link>
          <button className="btn primary" onClick={() => setEditing('new')}><Plus size={18} aria-hidden /> New recurring item</button>
        </>}
      />
      <ErrorText message={post.error} />
      {ledger.rules.length === 0 ? (
        <EmptyState title="Nothing recurring yet" text="Add rent, pay, subscriptions and other regular bills or income. Baseline can post them for you when they fall due." />
      ) : (
        <>
          <div className="list card">{active.map(row)}</div>
          {paused.length > 0 && <Section title="Paused"><div className="list card">{paused.map(row)}</div></Section>}
        </>
      )}
      {editing && <RecurringEditor existing={editing === 'new' ? undefined : editing} onClose={() => setEditing(null)} />}
    </>
  )
}
