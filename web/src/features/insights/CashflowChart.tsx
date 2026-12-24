import { useState } from 'react'
import type { CashflowBucket } from '../../domain/calculators'
import { formatSigned } from '../../domain/money'

// Income and expenses per period as paired bars on one axis. Each bar has a
// hover/focus tooltip, a legend sits above, and the same numbers are in the
// summary table beside the chart.

const HEIGHT = 180
const GAP = 2

export function CashflowChart({ buckets, label, currency }: {
  buckets: CashflowBucket[]
  label: (b: CashflowBucket) => string
  currency: string
}) {
  const [active, setActive] = useState<number | null>(null)
  const max = Math.max(1, ...buckets.flatMap((b) => [b.summary.income, b.summary.expenses]))
  const height = (v: number) => (v / max) * HEIGHT

  return (
    <figure className="chart">
      <div className="legend" aria-hidden>
        <span><i className="swatch income" />Income</span>
        <span><i className="swatch expense" />Expenses</span>
      </div>
      <div className="bars" style={{ height: HEIGHT }} role="list" aria-label="Income and expenses by period">
        {buckets.map((b, i) => (
          <div
            key={b.range.start.getTime()} className="bar-group" role="listitem" tabIndex={0}
            aria-label={`${label(b)}: income ${formatSigned(b.summary.income, currency)}, expenses ${formatSigned(b.summary.expenses, currency)}`}
            onMouseEnter={() => setActive(i)} onMouseLeave={() => setActive(null)}
            onFocus={() => setActive(i)} onBlur={() => setActive(null)}
          >
            <div className="bar income" style={{ height: height(b.summary.income), marginRight: GAP }} />
            <div className="bar expense" style={{ height: height(b.summary.expenses) }} />
            {active === i && (
              <div className="tooltip" role="tooltip">
                <strong>{label(b)}</strong>
                <span><i className="swatch income" />Income {formatSigned(b.summary.income, currency)}</span>
                <span><i className="swatch expense" />Expenses {formatSigned(b.summary.expenses, currency)}</span>
                <span>Net {formatSigned(b.summary.net, currency)}</span>
              </div>
            )}
          </div>
        ))}
      </div>
      <div className="bar-labels" aria-hidden>
        {buckets.map((b) => <span key={b.range.start.getTime()}>{label(b)}</span>)}
      </div>
    </figure>
  )
}
