import { useState } from 'react'
import { useHousehold } from '../../app/HouseholdContext'
import { Modal } from '../../components/Modal'
import { ErrorText, Field, Segmented, fromLocalInput, toLocalInput, useAction } from '../../components/forms'
import { createTransaction, updateTransaction } from '../../data/mutations'
import { parseAmount, toInput } from '../../domain/money'
import type { Transaction, TransactionKind } from '../../domain/types'
import { categoryAllows, isTransfer } from '../../domain/types'

/** Adds an entry, or edits `existing`. Calls `onSaved` with the entry's id. */
export function EntryEditor({ existing, onClose, onSaved }: {
  existing?: Transaction
  onClose: () => void
  onSaved?: (id: string) => void
}) {
  const { household, ledger } = useHousehold()
  const { busy, error, setError, run } = useAction()
  const accounts = ledger.accounts.filter((a) => !a.isArchived || a.id === existing?.accountID)
  const [kind, setKind] = useState<TransactionKind>(existing?.kind ?? 'expense')
  const [amount, setAmount] = useState(existing ? toInput(existing.amount) : '')
  const [payee, setPayee] = useState(existing?.payee ?? '')
  const [note, setNote] = useState(existing?.note ?? '')
  const [when, setWhen] = useState(() => toLocalInput(existing?.date ?? new Date()))
  const [accountID, setAccountID] = useState(existing?.accountID ?? accounts[0]?.id ?? '')
  const [categoryID, setCategoryID] = useState(existing?.categoryID ?? '')

  const categories = ledger.categories.filter(
    (c) => categoryAllows(c.kind, kind) && (!c.isArchived || c.id === existing?.categoryID))
  const currency = ledger.accounts.find((a) => a.id === accountID)?.currencyCode ?? 'USD'

  async function save() {
    const minor = parseAmount(amount)
    const date = fromLocalInput(when)
    if (minor === null) return setError('Enter an amount, like 12.50.')
    if (!date) return setError('Choose a date.')
    const draft = {
      amount: minor, kind, date, note: note.trim(), payee: payee.trim(),
      accountID: accountID || null, categoryID: isTransfer(kind) ? null : categoryID || null,
    }
    let id = existing?.id ?? ''
    await run(async () => {
      if (existing) await updateTransaction(household.id, ledger, existing.id, draft)
      else id = await createTransaction(household.id, ledger, draft)
    }, () => { onSaved?.(id); onClose() })
  }

  return (
    <Modal
      title={existing ? 'Edit entry' : 'New entry'}
      onClose={onClose}
      footer={
        <>
          <button className="btn quiet" onClick={onClose} disabled={busy}>Cancel</button>
          <button className="btn primary" onClick={save} disabled={busy}>{busy ? 'Saving…' : 'Save'}</button>
        </>
      }
    >
      <form className="stack" onSubmit={(e) => { e.preventDefault(); save() }}>
        <Segmented
          label="Kind" value={isTransfer(kind) ? 'transfer' : kind}
          options={[{ value: 'expense', label: 'Expense' }, { value: 'income', label: 'Income' }, { value: 'transfer', label: 'Transfer' }]}
          onChange={(choice) => {
            if (choice === 'transfer') {
              if (!isTransfer(kind)) setKind('transfer_out')
              return
            }
            setKind(choice)
            const current = ledger.categories.find((c) => c.id === categoryID)
            if (current && !categoryAllows(current.kind, choice)) setCategoryID('')
          }}
        />
        {isTransfer(kind) && (
          <>
            <Segmented
              label="Direction" value={kind}
              options={[{ value: 'transfer_out', label: 'Out of this account' }, { value: 'transfer_in', label: 'Into this account' }]}
              onChange={setKind}
            />
            <p className="muted small">
              A transfer moves money between your own accounts, like paying a credit card. It is not spending or
              income, so it has no category.
            </p>
          </>
        )}
        <Field label={`Amount (${currency})`}>
          <input inputMode="decimal" autoFocus value={amount} onChange={(e) => setAmount(e.target.value)} placeholder="0.00" aria-required />
        </Field>
        {!isTransfer(kind) && (
          <Field label="Category">
            <select value={categoryID} onChange={(e) => setCategoryID(e.target.value)} aria-required>
              <option value="">Choose…</option>
              {categories.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          </Field>
        )}
        <Field label="Account">
          <select value={accountID} onChange={(e) => setAccountID(e.target.value)} aria-required>
            <option value="">Choose…</option>
            {accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
          </select>
        </Field>
        <Field label={kind === 'income' ? 'From' : 'Payee'}>
          <input value={payee} onChange={(e) => setPayee(e.target.value)} maxLength={120} placeholder="Optional" />
        </Field>
        <Field label="Date and time">
          <input type="datetime-local" value={when} onChange={(e) => setWhen(e.target.value)} />
        </Field>
        <Field label="Note">
          <textarea value={note} onChange={(e) => setNote(e.target.value)} rows={2} maxLength={500} placeholder="Optional" />
        </Field>
        <ErrorText message={error} />
        <button type="submit" hidden />
      </form>
    </Modal>
  )
}
