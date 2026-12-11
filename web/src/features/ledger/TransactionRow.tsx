import { Link } from 'react-router'
import { Amount } from '../../components/ui'
import type { Transaction } from '../../domain/types'
import { SymbolBadge } from '../../lib/icons'
import { formatDate } from '../../lib/format'

export function TransactionRow({ transaction: t, showDate = false }: { transaction: Transaction; showDate?: boolean }) {
  const title = t.payee || t.categoryName
  const detail = [t.payee ? t.categoryName : null, t.accountName, showDate ? formatDate(t.date) : null]
    .filter(Boolean).join(' · ')
  return (
    <Link to={`/ledger/${t.id}`} className="list-row link-row">
      <SymbolBadge symbol={t.categorySymbolName} color={t.categoryColorHex} />
      <div className="grow">
        <div>{title}</div>
        <div className="muted small">{detail}{t.note ? ` · ${t.note}` : ''}</div>
      </div>
      <Amount value={t.amount} kind={t.kind} currency={t.currencyCode} />
    </Link>
  )
}
