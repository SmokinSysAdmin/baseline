import { useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import { useHousehold } from '../../app/HouseholdContext'
import { Amount, EmptyState, PageHeader } from '../../components/ui'
import { ConfirmDialog } from '../../components/ConfirmDialog'
import { useAction } from '../../components/forms'
import { deleteTransaction } from '../../data/mutations'
import { SymbolBadge } from '../../lib/icons'
import { EntryEditor } from './EntryEditor'
import { KIND_LABELS } from '../../domain/types'

export function TransactionDetailPage() {
  const { id } = useParams()
  const navigate = useNavigate()
  const { household, ledger } = useHousehold()
  const [editing, setEditing] = useState(false)
  const [confirming, setConfirming] = useState(false)
  const remove = useAction()
  const t = ledger.transactions.find((x) => x.id === id)
  if (!t) return <EmptyState title="Entry not found" text="It may have been deleted on another device." />
  const rule = t.originRuleID ? ledger.rules.find((r) => r.id === t.originRuleID) : undefined

  return (
    <>
      <PageHeader
        title={t.payee || t.categoryName}
        actions={
          <>
            <Link to="/ledger" className="btn quiet">Back</Link>
            <button className="btn quiet" onClick={() => setEditing(true)}>Edit</button>
            <button className="btn danger" onClick={() => setConfirming(true)}>Delete</button>
          </>
        }
      />
      <div className="card detail">
        <div className="row gap">
          <SymbolBadge symbol={t.categorySymbolName} color={t.categoryColorHex} size={44} />
          <span className="big"><Amount value={t.amount} kind={t.kind} currency={t.currencyCode} /></span>
        </div>
        <dl className="pairs">
          <dt>Date</dt><dd>{t.date.toLocaleString(undefined, { dateStyle: 'full', timeStyle: 'short' })}</dd>
          <dt>Kind</dt><dd>{KIND_LABELS[t.kind]}</dd>
          <dt>Category</dt><dd>{t.categoryName}</dd>
          <dt>Account</dt><dd>{t.accountName}</dd>
          {t.payee && <><dt>Payee</dt><dd>{t.payee}</dd></>}
          {t.note && <><dt>Note</dt><dd>{t.note}</dd></>}
          {rule && <><dt>Recurring</dt><dd>{rule.name}</dd></>}
        </dl>
      </div>
      {editing && <EntryEditor existing={t} onClose={() => setEditing(false)} />}
      {confirming && (
        <ConfirmDialog
          title="Delete this entry?"
          message="It's removed for everyone in the household. This can't be undone."
          actionLabel="Delete entry"
          busy={remove.busy}
          error={remove.error}
          onClose={() => setConfirming(false)}
          onConfirm={() => remove.run(() => deleteTransaction(household.id, t.id), () => navigate('/ledger', { replace: true }))}
        />
      )}
    </>
  )
}
