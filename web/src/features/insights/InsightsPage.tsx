import { useState } from 'react'
import { useHousehold } from '../../app/HouseholdContext'
import { Amount, Balance, EmptyState, Meter, PageHeader, Section } from '../../components/ui'
import { PeriodPicker } from '../../components/PeriodPicker'
import { cashflow, cashflowBuckets, categoryBreakdown } from '../../domain/calculators'
import { rangeFor, shifted } from '../../domain/calendar'
import type { DateRange, DateRangeScope, TransactionKind } from '../../domain/types'
import { SymbolBadge } from '../../lib/icons'
import { usePreferences } from '../../lib/preferences'
import { formatPercent } from '../../lib/format'
import { CashflowChart } from './CashflowChart'

const SCOPES: DateRangeScope[] = ['week', 'month', 'year']
/** How many periods the trend chart shows, and what each bar is. */
const TREND: Record<DateRangeScope, { count: number; bucket: DateRangeScope }> = {
  week: { count: 8, bucket: 'week' },
  month: { count: 6, bucket: 'month' },
  year: { count: 12, bucket: 'month' },
}

const periodLabel = (scope: DateRangeScope, r: DateRange): string => {
  if (scope === 'year') return String(r.start.getFullYear())
  if (scope === 'month') return r.start.toLocaleDateString(undefined, { month: 'long', year: 'numeric' })
  const last = new Date(r.end.getTime() - 1)
  return `${r.start.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })} – ${last.toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })}`
}

export function InsightsPage() {
  const { ledger } = useHousehold()
  const { firstWeekday } = usePreferences()
  const [scope, setScope] = useState<DateRangeScope>('month')
  const [range, setRange] = useState<DateRange>(() => rangeFor('month', new Date(), firstWeekday))
  const [kind, setKind] = useState<TransactionKind>('expense')
  const currency = ledger.accounts[0]?.currencyCode ?? 'USD'

  const changeScope = (next: DateRangeScope) => {
    setScope(next)
    setRange(rangeFor(next, range.start, firstWeekday))
  }

  const summary = cashflow(ledger.transactions, range)
  const breakdown = categoryBreakdown(ledger.transactions, kind, range)
  const trend = TREND[scope]
  const trendRange = scope === 'year'
    ? range
    : { start: shifted(range, -(trend.count - 1), scope, firstWeekday).start, end: range.end }
  const buckets = cashflowBuckets(ledger.transactions, trendRange, trend.bucket, firstWeekday)
  const bucketLabel = (b: { range: DateRange }) =>
    trend.bucket === 'week'
      ? b.range.start.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
      : b.range.start.toLocaleDateString(undefined, { month: 'short' })

  return (
    <>
      <PageHeader title="Insights" />
      <div className="toolbar">
        <div className="segmented" role="tablist" aria-label="Period">
          {SCOPES.map((s) => (
            <button key={s} role="tab" aria-selected={scope === s} onClick={() => changeScope(s)}>
              {s[0].toUpperCase() + s.slice(1)}
            </button>
          ))}
        </div>
        <PeriodPicker
          label={periodLabel(scope, range)}
          onPrevious={() => setRange(shifted(range, -1, scope, firstWeekday))}
          onNext={() => setRange(shifted(range, 1, scope, firstWeekday))}
        />
      </div>

      <div className="grid two">
        <div className="card">
          <dl className="stats">
            <div><dt>Income</dt><dd><Amount value={summary.income} kind="income" currency={currency} /></dd></div>
            <div><dt>Expenses</dt><dd><Amount value={summary.expenses} kind="expense" currency={currency} /></dd></div>
            <div><dt>Net</dt><dd><Balance value={summary.net} currency={currency} /></dd></div>
            <div><dt>Saved</dt><dd>{summary.savingsRate === null ? '—' : formatPercent(summary.savingsRate)}</dd></div>
          </dl>
        </div>
        <div className="card">
          <CashflowChart buckets={buckets} label={bucketLabel} currency={currency} />
        </div>
      </div>

      <Section
        title={kind === 'expense' ? 'Spending by category' : 'Income by category'}
        action={
          <div className="segmented small" role="tablist" aria-label="Kind">
            <button role="tab" aria-selected={kind === 'expense'} onClick={() => setKind('expense')}>Spending</button>
            <button role="tab" aria-selected={kind === 'income'} onClick={() => setKind('income')}>Income</button>
          </div>
        }
      >
        {breakdown.slices.length === 0 ? (
          <EmptyState title="Nothing in this period" text="Entries in this period will be broken down by category here." />
        ) : (
          <div className="list card">
            {breakdown.slices.map((s) => (
              <div className="list-row" key={s.categoryID ?? 'none'}>
                <SymbolBadge symbol={s.symbolName || 'tag.fill'} color={s.colorHex || '#5C6B6E'} />
                <div className="grow">
                  <div className="row between">
                    <span>{s.categoryName}</span>
                    <span><Amount value={s.amount} kind={kind} currency={currency} /> <span className="muted small">{formatPercent(s.share)}</span></span>
                  </div>
                  <Meter fraction={s.share} state="under" />
                </div>
              </div>
            ))}
          </div>
        )}
      </Section>
    </>
  )
}
