import { Link } from 'react-router'
import { Amount } from '../../components/ui'
import type { Transaction } from '../../domain/types'
import { SymbolBadge } from '../../lib/icons'
import { formatDate } from '../../lib/format'

/** In reconcile mode a row has a tick box; shift-click ticks a range. */
export interface RowSelection {
  checked: boolean
  onToggle: (shiftKey: boolean) => void
}

export function TransactionRow({ transaction: t, showDate = false, selection }: {
  transaction: Transaction
  showDate?: boolean
  selection?: RowSelection
}) {
  const title = t.payee || t.categoryName
  const detail = [t.payee ? t.categoryName : null, t.accountName, showDate ? formatDate(t.date) : null]
    .filter(Boolean).join(' · ')
  const body = (
    <>
      <SymbolBadge symbol={t.categorySymbolName} color={t.categoryColorHex} />
      <div className="grow">
        <div>{title}{!t.isReconciled && <span className="pill unreconciled">Not reconciled</span>}</div>
        <div className="muted small">{detail}{t.note ? ` · ${t.note}` : ''}</div>
      </div>
      <Amount value={t.amount} kind={t.kind} currency={t.currencyCode} />
    </>
  )
  if (selection) {
    // The whole row takes the click, so Shift is seen whether the box or the
    // text is clicked; a click on the box (or Space on it) bubbles up here.
    return (
      <div className="list-row select-row" onClick={(e) => selection.onToggle(e.shiftKey)}>
        <input type="checkbox" checked={selection.checked} aria-label={`Select ${title}`} onChange={() => {}} />
        {body}
      </div>
    )
  }
  return <Link to={`/ledger/${t.id}`} className="list-row link-row">{body}</Link>
}
