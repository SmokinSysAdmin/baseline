import { useState } from 'react'
import { useHousehold } from '../../app/HouseholdContext'
import { Modal } from '../../components/Modal'
import { ConfirmDialog } from '../../components/ConfirmDialog'
import { ErrorText, Field, Segmented, fromLocalInput, toDateInput, useAction } from '../../components/forms'
import { createRule, deleteRule, setRuleActive, updateRule } from '../../data/mutations'
import { parseAmount, toInput } from '../../domain/money'
import type { Cadence, RecurringRule, TransactionKind } from '../../domain/types'
import { categoryAllows } from '../../domain/types'

export function RecurringEditor({ existing, onClose }: { existing?: RecurringRule; onClose: () => void }) {
  const { household, ledger } = useHousehold()
  const { busy, error, setError, run } = useAction()
  const [name, setName] = useState(existing?.name ?? '')
  const [kind, setKind] = useState<TransactionKind>(existing?.kind ?? 'expense')
  const [amount, setAmount] = useState(existing ? toInput(existing.amount) : '')
  const [cadence, setCadence] = useState<Cadence>(existing?.cadence ?? 'monthly')
  const [start, setStart] = useState(() => toDateInput(existing?.anchorDate ?? new Date()))
  const [end, setEnd] = useState(existing?.endDate ? toDateInput(existing.endDate) : '')
  const [autoPost, setAutoPost] = useState(existing?.autoPost ?? false)
  const [note, setNote] = useState(existing?.note ?? '')
  const [accountID, setAccountID] = useState(existing?.accountID ?? ledger.accounts.find((a) => !a.isArchived)?.id ?? '')
  const [categoryID, setCategoryID] = useState(existing?.categoryID ?? '')
  const [deleting, setDeleting] = useState(false)
  const categories = ledger.categories.filter((c) => categoryAllows(c.kind, kind) && (!c.isArchived || c.id === existing?.categoryID))

  function save() {
    const minor = parseAmount(amount)
    if (minor === null) return setError('Enter an amount, like 1200.00.')
    // A changed start keeps the original time of day, so occurrences don't shift.
    const anchor = fromLocalInput(start)
    if (!anchor) return setError('Choose a start date.')
    if (existing) anchor.setHours(existing.anchorDate.getHours(), existing.anchorDate.getMinutes(), 0, 0)
    const endDate = end ? fromLocalInput(end) : null
    if (endDate) endDate.setHours(23, 59, 59, 0)
    const draft = {
      name, amount: minor, kind, cadence, anchorDate: anchor, endDate, autoPost, note: note.trim(),
      accountID: accountID || null, categoryID: categoryID || null,
    }
    run(() => (existing ? updateRule(household.id, ledger, existing.id, draft) : createRule(household.id, draft)), onClose)
  }

  if (deleting && existing) {
    return (
      <ConfirmDialog
        title={`Delete ${existing.name}?`}
        message="It stops repeating. Entries it already posted stay in the ledger."
        actionLabel="Delete" busy={busy} error={error} onClose={() => setDeleting(false)}
        onConfirm={() => run(() => deleteRule(household.id, existing.id), onClose)}
      />
    )
  }

  return (
    <Modal
      title={existing ? 'Edit recurring item' : 'New recurring item'}
      onClose={onClose}
      footer={<>
        {existing && <>
          <button className="btn quiet" disabled={busy}
            onClick={() => run(() => setRuleActive(household.id, ledger, existing.id, !existing.isActive), onClose)}>
            {existing.isActive ? 'Pause' : 'Resume'}
          </button>
          <button className="btn danger" onClick={() => setDeleting(true)} disabled={busy}>Delete</button>
        </>}
        <span className="grow" />
        <button className="btn quiet" onClick={onClose} disabled={busy}>Cancel</button>
        <button className="btn primary" onClick={save} disabled={busy}>{busy ? 'Saving…' : 'Save'}</button>
      </>}
    >
      <form className="stack" onSubmit={(e) => { e.preventDefault(); save() }}>
        <Field label="Name"><input value={name} onChange={(e) => setName(e.target.value)} autoFocus maxLength={80} placeholder="Rent" /></Field>
        <Segmented label="Kind" value={kind} onChange={(k) => { setKind(k); setCategoryID('') }}
          options={[{ value: 'expense', label: 'Bill' }, { value: 'income', label: 'Income' }]} />
        <Field label="Amount"><input inputMode="decimal" value={amount} onChange={(e) => setAmount(e.target.value)} placeholder="0.00" /></Field>
        <Field label="Repeats">
          <select value={cadence} onChange={(e) => setCadence(e.target.value as Cadence)}>
            <option value="weekly">Weekly</option>
            <option value="biweekly">Every 2 weeks</option>
            <option value="monthly">Monthly</option>
            <option value="yearly">Yearly</option>
          </select>
        </Field>
        <div className="row gap wrap">
          <Field label="First date"><input type="date" value={start} onChange={(e) => setStart(e.target.value)} /></Field>
          <Field label="Last date (optional)"><input type="date" value={end} onChange={(e) => setEnd(e.target.value)} /></Field>
        </div>
        <Field label="Category">
          <select value={categoryID} onChange={(e) => setCategoryID(e.target.value)}>
            <option value="">None</option>
            {categories.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
          </select>
        </Field>
        <Field label="Account">
          <select value={accountID} onChange={(e) => setAccountID(e.target.value)}>
            <option value="">None</option>
            {ledger.accounts.filter((a) => !a.isArchived || a.id === existing?.accountID).map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
          </select>
        </Field>
        <label className="check"><input type="checkbox" checked={autoPost} onChange={(e) => setAutoPost(e.target.checked)} /> Record it automatically when it's due</label>
        <Field label="Note"><input value={note} onChange={(e) => setNote(e.target.value)} maxLength={500} placeholder="Optional" /></Field>
        <ErrorText message={error} />
        <button type="submit" hidden />
      </form>
    </Modal>
  )
}
