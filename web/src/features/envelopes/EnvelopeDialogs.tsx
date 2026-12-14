import { useState } from 'react'
import { useHousehold } from '../../app/HouseholdContext'
import { ErrorText, Field, useAction } from '../../components/forms'
import { Modal } from '../../components/Modal'
import { localDay, type Envelope, type EnvelopeEntry } from '../../domain/envelopes'
import { formatSigned, parseAmount, parseSignedAmount, toInput } from '../../domain/money'
import {
  adjustEnvelope, moveBetweenEnvelopes, setEnvelopeAmounts, undoEnvelopeEntry,
} from '../../data/mutations'

export type DialogMode = 'set' | 'add' | 'remove' | 'move'

const TITLES: Record<DialogMode, string> = {
  set: 'Set the amount', add: 'Add money', remove: 'Take money out', move: 'Move money',
}

export function EnvelopeDialog({ mode, envelope, envelopes, currency, onClose }: {
  mode: DialogMode
  envelope: Envelope
  envelopes: Envelope[]
  currency: string
  onClose: () => void
}) {
  const { household } = useHousehold()
  const { busy, error, setError, run } = useAction()
  const [amount, setAmount] = useState(mode === 'set' && envelope.available !== null ? toInput(envelope.available) : '')
  const [note, setNote] = useState('')
  const others = envelopes.filter((e) => e.category.id !== envelope.category.id)
  const [target, setTarget] = useState(others[0]?.category.id ?? '')

  function save() {
    if (mode !== 'set' && /^\s*[-\u2212]/.test(amount)) return setError('Enter the amount without a minus sign.')
    const value = mode === 'set' ? parseSignedAmount(amount) : parseAmount(amount)
    if (value === null) return setError('Enter an amount, like 50 or 50.00.')
    // Saving the amount it already has would only restart its history.
    if (mode === 'set' && value === envelope.available) return onClose()
    const h = household.id
    const id = envelope.category.id
    run(() => {
      switch (mode) {
        case 'set': return setEnvelopeAmounts(h, [{ categoryID: id, amount: value }], localDay(new Date()))
        case 'add': return adjustEnvelope(h, id, value, note)
        case 'remove': return adjustEnvelope(h, id, -value, note)
        case 'move': return moveBetweenEnvelopes(h, id, target, value)
      }
    }, onClose)
  }

  return (
    <Modal title={`${TITLES[mode]} · ${envelope.category.name}`} onClose={() => { if (!busy) onClose() }} footer={<>
      <button className="btn quiet" onClick={onClose} disabled={busy}>Cancel</button>
      <button className="btn primary" onClick={save} disabled={busy || !amount.trim() || (mode === 'move' && !target)}>
        {busy ? 'Saving…' : TITLES[mode]}
      </button>
    </>}>
      {envelope.available !== null && (
        <p className="muted">{envelope.category.name} has {formatSigned(envelope.available, currency)} now.</p>
      )}
      <Field label={mode === 'set' ? "What's in it right now" : 'Amount'}
        hint={mode === 'set' ? 'Spending dated after today comes out of this. Negative if it is overspent.' : undefined}>
        <input inputMode="decimal" autoFocus value={amount} placeholder="0.00" onChange={(e) => setAmount(e.target.value)}
          onKeyDown={(e) => { if (e.key === 'Enter') save() }} />
      </Field>
      {mode === 'move' && (
        <Field label="To envelope">
          <select value={target} onChange={(e) => setTarget(e.target.value)}>
            {others.map((e) => (
              <option key={e.category.id} value={e.category.id}>
                {e.category.name}{e.available !== null ? ` (${formatSigned(e.available, currency)})` : ''}
              </option>
            ))}
          </select>
        </Field>
      )}
      {(mode === 'add' || mode === 'remove') && (
        <Field label="Note (optional)">
          <input value={note} maxLength={200} onChange={(e) => setNote(e.target.value)} placeholder="e.g. Birthday money" />
        </Field>
      )}
      <ErrorText message={error} />
    </Modal>
  )
}

/** What changed an envelope since its amount was set, with undo. */
export function EnvelopeHistory({ envelope, envelopes, currency, onSet }: {
  envelope: Envelope
  envelopes: Envelope[]
  currency: string
  onSet: () => void
}) {
  const { household, ledger } = useHousehold()
  const { busy, error, run } = useAction()
  const nameOf = (id: string) => envelopes.find((e) => e.category.id === id)?.category.name ?? 'another envelope'

  function describe(entry: EnvelopeEntry): string {
    const money = formatSigned(Math.abs(entry.amount), currency)
    if (entry.kind === 'start') return `Set to ${formatSigned(entry.amount, currency)}`
    if (entry.moveID) {
      const other = ledger.envelopeEntries.find((e) => e.moveID === entry.moveID && e.id !== entry.id)
      const name = other ? nameOf(other.categoryID) : 'another envelope'
      return entry.amount < 0 ? `Moved ${money} to ${name}` : `Moved ${money} from ${name}`
    }
    return `${entry.amount > 0 ? 'Added' : 'Took out'} ${money}${entry.note ? ` · ${entry.note}` : ''}`
  }

  return (
    <div className="envelope-history">
      <ul>
        {envelope.history.map((entry) => (
          <li key={entry.id} className="row between">
            <span>
              <span className="muted small">{entry.occurredAt.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })}</span>{' '}
              {describe(entry)}
            </span>
            {/* A starting amount is changed by setting a new one: undoing it would
                bring back an older start, with figures from before it. */}
            {entry.kind === 'adjust' && (
              <button className="btn link small" disabled={busy}
                onClick={() => run(() => undoEnvelopeEntry(household.id, entry))}>Undo</button>
            )}
          </li>
        ))}
      </ul>
      {envelope.spent + envelope.refunded > 0 && (
        <p className="muted small">
          Reconciled spending since then: {formatSigned(envelope.spent, currency)}
          {envelope.refunded > 0 && <>, refunds {formatSigned(envelope.refunded, currency)}</>}.
        </p>
      )}
      <ErrorText message={error} />
      <button className="btn quiet small" onClick={onSet}>Set a new amount</button>
    </div>
  )
}
