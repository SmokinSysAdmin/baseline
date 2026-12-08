import { useState } from 'react'
import { useHousehold } from '../../app/HouseholdContext'
import { Balance, EmptyState, Meter, PageHeader } from '../../components/ui'
import { PeriodPicker } from '../../components/PeriodPicker'
import { budgetReport, type BudgetReport } from '../../domain/calculators'
import { monthOf, nextMonth, previousMonth } from '../../domain/calendar'
import { formatSigned } from '../../domain/money'
import type { MonthKey } from '../../domain/types'
import { SymbolBadge } from '../../lib/icons'
import { Plus } from 'lucide-react'
import { BudgetEditor } from './BudgetEditor'
import type { Budget } from '../../domain/types'
import { formatMonth, formatPercent } from '../../lib/format'

const STATE_LABEL = { under: 'On track', nearLimit: 'Near limit', over: 'Over' } as const

export function BudgetsPage() {
  const { ledger } = useHousehold()
  const [month, setMonth] = useState<MonthKey>(() => monthOf(new Date()))
  const [editing, setEditing] = useState<Budget | 'new' | null>(null)
  const currency = ledger.accounts[0]?.currencyCode ?? 'USD'
  const reports = ledger.budgets
    .map((b) => budgetReport(b, month, ledger.transactions))
    .filter((r): r is BudgetReport => r !== null)
  const inactive = ledger.budgets.filter((b) => !reports.some((r) => r.budgetID === b.id))

  return (
    <>
      <PageHeader title="Budgets" actions={
        <button className="btn primary" onClick={() => setEditing('new')}><Plus size={18} aria-hidden /> New budget</button>
      } />
      <PeriodPicker
        label={formatMonth(month.year, month.month)}
        onPrevious={() => setMonth(previousMonth(month))}
        onNext={() => setMonth(nextMonth(month))}
      />
      {reports.length === 0 ? (
        <EmptyState
          title={ledger.budgets.length === 0 ? 'No budgets yet' : 'No budget covers this month'}
          text="Budgets set a monthly limit per category and show what's left as you spend."
        />
      ) : (
        reports.map((r) => (
          <BudgetCard key={r.budgetID} report={r} currency={currency}
            onEdit={() => setEditing(ledger.budgets.find((b) => b.id === r.budgetID) ?? null)} />
        ))
      )}
      {inactive.length > 0 && (
        <p className="muted small">
          Not running this month:{' '}
          {inactive.map((b, i) => (
            <span key={b.id}>{i > 0 && ', '}<button className="link" onClick={() => setEditing(b)}>{b.name}</button></span>
          ))}
        </p>
      )}
      {editing && <BudgetEditor existing={editing === 'new' ? undefined : editing} onClose={() => setEditing(null)} />}
    </>
  )
}

function BudgetCard({ report: r, currency, onEdit }: { report: BudgetReport; currency: string; onEdit: () => void }) {
  return (
    <section className="card budget">
      <div className="budget-head">
        <h2>{r.budgetName}</h2>
        <div className="row gap">
          <span className={`pill ${r.overallState}`}>{STATE_LABEL[r.overallState]}</span>
          <button className="btn quiet small" onClick={onEdit}>Edit</button>
        </div>
      </div>
      {r.totalLimit !== null && (
        <>
          <p className="muted">
            {formatSigned(r.totalSpent, currency)} of {formatSigned(r.totalLimit, currency)} spent ·{' '}
            <Balance value={r.totalRemaining ?? 0} currency={currency} /> left
          </p>
          <Meter
            fraction={r.totalLimit === 0 ? 0 : r.totalSpent / r.totalLimit}
            state={r.totalSpent > r.totalLimit ? 'over' : r.totalLimit && r.totalSpent / r.totalLimit >= 0.8 ? 'nearLimit' : 'under'}
          />
        </>
      )}
      <div className="lines">
        {r.lines.map((l) => (
          <div key={l.categoryID} className="line">
            <SymbolBadge symbol={l.symbolName} color={l.colorHex} size={30} />
            <div className="grow">
              <div className="row between">
                <span>{l.categoryName}</span>
                <span className="small">
                  {formatSigned(l.spent, currency)} / {formatSigned(l.limit, currency)}
                  <span className={`muted ${l.state}`}> · {l.state === 'over' ? `${formatSigned(-l.remaining, currency)} over` : formatPercent(l.fraction)}</span>
                </span>
              </div>
              <Meter fraction={l.fraction} state={l.state} />
            </div>
          </div>
        ))}
      </div>
    </section>
  )
}
