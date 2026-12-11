import type { ReactNode } from 'react'
import { formatAmount, formatSigned } from '../domain/money'
import type { TransactionKind } from '../domain/types'
import { signOf } from '../domain/types'

export function PageHeader({ title, actions }: { title: string; actions?: ReactNode }) {
  return (
    <header className="page-header">
      <h1>{title}</h1>
      {actions && <div className="row gap">{actions}</div>}
    </header>
  )
}

/** An entry amount, coloured by direction. */
export function Amount({ value, kind, currency, plus = false }: { value: number; kind: TransactionKind; currency: string; plus?: boolean }) {
  return (
    <span className={`amount ${signOf(kind) > 0 && value !== 0 ? 'positive' : ''}`}>
      {formatAmount(value, kind, currency, plus ? 'alwaysShowPlus' : 'minusOnly')}
    </span>
  )
}

/** A balance or net, red when negative. */
export function Balance({ value, currency, className = '' }: { value: number; currency: string; className?: string }) {
  return <span className={`amount ${value < 0 ? 'negative' : ''} ${className}`}>{formatSigned(value, currency)}</span>
}

export function EmptyState({ title, text }: { title: string; text: string }) {
  return (
    <div className="empty">
      <h2>{title}</h2>
      <p className="muted">{text}</p>
    </div>
  )
}

/** A horizontal progress bar; turns amber near the limit and red over it. */
export function Meter({ fraction, state }: { fraction: number; state: 'under' | 'nearLimit' | 'over' }) {
  return (
    <div className={`meter ${state}`} role="presentation">
      <div style={{ width: `${Math.min(Math.max(fraction, 0), 1) * 100}%` }} />
    </div>
  )
}

export function Section({ title, children, action }: { title: string; children: ReactNode; action?: ReactNode }) {
  return (
    <section className="section">
      <div className="section-head">
        <h2>{title}</h2>
        {action}
      </div>
      {children}
    </section>
  )
}
