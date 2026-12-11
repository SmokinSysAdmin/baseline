import { useState } from 'react'
import { useHousehold } from '../../app/HouseholdContext'
import { Balance, EmptyState, Meter, PageHeader, Section } from '../../components/ui'
import { ErrorText, useAction } from '../../components/forms'
import { setBudgetActive } from '../../data/mutations'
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
  const { household, ledger } = useHousehold()
  const [month, setMonth] = useState<MonthKey>(() => monthOf(new Date()))
  const [editing, setEditing] = useState<Budget | 'new' | null>(null)
  const toggle = useAction()
  const currency = ledger.accounts[0]?.currencyCode ?? 'USD'
  const reports = ledger.budgets
    .map((b) => budgetReport(b, month, ledger.transactions))
    .filter((r): r is BudgetReport => r !== null)
  const paused = ledger.budgets.filter((b) => !b.isActive).sort((a, b) => a.name.localeCompare(b.name))
  // Switched on, but their months don't include this one.
  const elsewhere = ledger.budgets.filter((b) => b.isActive && !reports.some((r) => r.budgetID === b.id))
  const setActive = (b: Budget, isActive: boolean) => toggle.run(() => setBudgetActive(household.id, b.id, isActive))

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
      <ErrorText message={toggle.error} />
      {reports.length === 0 ? (
        <EmptyState
          title={ledger.budgets.length === 0 ? 'No budgets yet' : 'No budget running this month'}
          text="Budgets set a monthly limit per category and show what's left as you spend."
        />
      ) : (
        reports.map((r) => (
          <BudgetCard key={r.budgetID} report={r} currency={currency} busy={toggle.busy}
            onEdit={() => setEditing(ledger.budgets.find((b) => b.id === r.budgetID) ?? null)}
            onPause={() => {
              const b = ledger.budgets.find((x) => x.id === r.budgetID)
              if (b) void setActive(b, false)
            }} />
        ))
      )}
      {paused.length > 0 && (
        <Section title="Paused">
          <div className="list card">
            {paused.map((b) => (
              <div key={b.id} className="list-row">
                <div className="grow">
                  <div>{b.name} <span className="pill">Paused</span></div>
                  <div className="muted small">Counts nothing until you resume it.</div>
                </div>
                <button className="btn quiet small" onClick={() => setEditing(b)}>Edit</button>
                <button className="btn primary small" disabled={toggle.busy} onClick={() => void setActive(b, true)}>Resume</button>
              </div>
            ))}
          </div>
        </Section>
      )}
      {elsewhere.length > 0 && (
        <Section title="Not in this month">
          <div className="list card">
            {elsewhere.map((b) => (
              <div key={b.id} className="list-row">
                <div className="grow">
                  <div>{b.name}</div>
                  <div className="muted small">{monthsCovered(b)}</div>
                </div>
                <button className="btn quiet small" onClick={() => setEditing(b)}>Edit</button>
              </div>
            ))}
          </div>
        </Section>
      )}
      {editing && <BudgetEditor existing={editing === 'new' ? undefined : editing} onClose={() => setEditing(null)} />}
    </>
  )
}

/** Which months a budget applies to, e.g. "Jan 2027 onwards". */
function monthsCovered(b: Budget): string {
  const start = formatMonth(b.startMonth.year, b.startMonth.month)
  if (!b.repeatsMonthly) return `${start} only`
  return b.endMonth ? `${start} to ${formatMonth(b.endMonth.year, b.endMonth.month)}` : `${start} onwards`
}

function BudgetCard({ report: r, currency, busy, onEdit, onPause }: {
  report: BudgetReport; currency: string; busy: boolean; onEdit: () => void; onPause: () => void
}) {
  return (
    <section className="card budget">
      <div className="budget-head">
        <h2>{r.budgetName}</h2>
        <div className="row gap">
          <span className={`pill ${r.overallState}`}>{STATE_LABEL[r.overallState]}</span>
          <button className="btn quiet small" onClick={onEdit}>Edit</button>
          <button className="btn quiet small" disabled={busy} onClick={onPause}>Pause</button>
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
