import { Balance } from '../../components/ui'
import { leftToAssign, type Envelope } from '../../domain/envelopes'

/**
 * "Left to put in envelopes": net worth minus what the envelopes hold, the
 * zero-based budgeting figure. The aim is to bring it to zero.
 */
export function LeftToAssign({ netWorth, envelopes, currency, detailed = false }: {
  netWorth: number
  envelopes: readonly Envelope[]
  currency: string
  /** Explains how the figure is worked out, for the Envelopes page. */
  detailed?: boolean
}) {
  // Until an envelope has an amount there is no budget to compare against.
  if (!envelopes.some((e) => e.available !== null)) return null
  const left = leftToAssign(netWorth, envelopes)
  const message = left === 0
    ? 'Every dollar has a job.'
    : left > 0
      ? 'Put this into envelopes to give it a job.'
      : 'Your envelopes hold more than you have. Take some out, or cover overspending, to bring this to zero.'

  return (
    <div className="left-to-assign">
      <span className="muted small">Left to put in envelopes</span>
      <Balance value={left} currency={currency} />
      <span className="muted small">
        {message}
        {detailed && ' It is your net worth minus what your envelopes hold; an overspent envelope counts as nothing set aside. Spending that isn’t reconciled yet lowers it until you reconcile it.'}
      </span>
    </div>
  )
}
