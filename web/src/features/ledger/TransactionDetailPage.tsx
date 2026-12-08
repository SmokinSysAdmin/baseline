import { Link, useParams } from 'react-router'
import { useHousehold } from '../../app/HouseholdContext'
import { Amount, EmptyState, PageHeader } from '../../components/ui'
import { SymbolBadge } from '../../lib/icons'

export function TransactionDetailPage() {
  const { id } = useParams()
  const { ledger } = useHousehold()
  const t = ledger.transactions.find((x) => x.id === id)
  if (!t) return <EmptyState title="Entry not found" text="It may have been deleted on another device." />
  const rule = t.originRuleID ? ledger.rules.find((r) => r.id === t.originRuleID) : undefined

  return (
    <>
      <PageHeader title={t.payee || t.categoryName} actions={<Link to="/ledger" className="btn quiet">Back</Link>} />
      <div className="card detail">
        <div className="row gap">
          <SymbolBadge symbol={t.categorySymbolName} color={t.categoryColorHex} size={44} />
          <span className="big"><Amount value={t.amount} kind={t.kind} currency={t.currencyCode} /></span>
        </div>
        <dl className="pairs">
          <dt>Date</dt><dd>{t.date.toLocaleString(undefined, { dateStyle: 'full', timeStyle: 'short' })}</dd>
          <dt>Kind</dt><dd>{t.kind === 'income' ? 'Income' : 'Expense'}</dd>
          <dt>Category</dt><dd>{t.categoryName}</dd>
          <dt>Account</dt><dd>{t.accountName}</dd>
          {t.payee && <><dt>Payee</dt><dd>{t.payee}</dd></>}
          {t.note && <><dt>Note</dt><dd>{t.note}</dd></>}
          {rule && <><dt>Recurring</dt><dd>{rule.name}</dd></>}
        </dl>
      </div>
    </>
  )
}
