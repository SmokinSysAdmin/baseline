import { useState } from 'react'
import { useHousehold } from '../../app/HouseholdContext'
import { Modal } from '../../components/Modal'
import { ColorPicker, ErrorText, Field, IconPicker, Segmented, useAction } from '../../components/forms'
import { ConfirmDialog } from '../../components/ConfirmDialog'
import {
  createAccount, deleteAccount, setAccountArchived, updateAccount, type AccountDeleteStrategy,
} from '../../data/mutations'
import { ACCOUNT_ICON_GROUPS, DEFAULT_SWATCH, currencyCodes } from '../../domain/catalog'
import { parseAmount, toInput } from '../../domain/money'
import type { Account, AccountKind } from '../../domain/types'

export function AccountEditor({ existing, onClose }: { existing?: Account; onClose: () => void }) {
  const { household, ledger } = useHousehold()
  const { busy, error, setError, run } = useAction()
  const [name, setName] = useState(existing?.name ?? '')
  const [kind, setKind] = useState<AccountKind>(existing?.kind ?? 'cash')
  const [balance, setBalance] = useState(existing ? toInput(Math.abs(existing.openingBalance)) : '0.00')
  const [owed, setOwed] = useState((existing?.openingBalance ?? 0) < 0)
  const [currency, setCurrency] = useState(existing?.currencyCode ?? ledger.accounts[0]?.currencyCode ?? 'USD')
  const [symbol, setSymbol] = useState(existing?.symbolName ?? 'banknote.fill')
  const [color, setColor] = useState(existing?.colorHex ?? DEFAULT_SWATCH)
  const [deleting, setDeleting] = useState(false)

  async function save() {
    const minor = parseAmount(balance || '0')
    if (minor === null) return setError('Enter a starting balance, like 250.00.')
    const draft = {
      name, kind, openingBalance: owed ? -minor : minor, currencyCode: currency, symbolName: symbol, colorHex: color,
      sortIndex: existing?.sortIndex ?? ledger.accounts.length,
    }
    await run(() => (existing ? updateAccount(household.id, existing.id, draft) : createAccount(household.id, draft)), onClose)
  }

  if (deleting && existing) return <DeleteAccount account={existing} onClose={() => setDeleting(false)} onDeleted={onClose} />

  return (
    <Modal
      title={existing ? 'Edit account' : 'New account'}
      onClose={onClose}
      footer={<>
        {existing && <>
          <button className="btn quiet" disabled={busy}
            onClick={() => run(() => setAccountArchived(household.id, existing.id, !existing.isArchived), onClose)}>
            {existing.isArchived ? 'Unarchive' : 'Archive'}
          </button>
          <button className="btn danger" onClick={() => setDeleting(true)} disabled={busy}>Delete</button>
        </>}
        <span className="grow" />
        <button className="btn quiet" onClick={onClose} disabled={busy}>Cancel</button>
        <button className="btn primary" onClick={save} disabled={busy}>{busy ? 'Saving…' : 'Save'}</button>
      </>}
    >
      <form className="stack" onSubmit={(e) => { e.preventDefault(); save() }}>
        <Field label="Name"><input value={name} onChange={(e) => setName(e.target.value)} autoFocus maxLength={80} /></Field>
        <Segmented label="Type" value={kind} onChange={setKind}
          options={[{ value: 'cash', label: 'Cash or bank' }, { value: 'card', label: 'Card' }]} />
        <Field label="Starting balance" hint="What the account held before the first entry you record in Baseline.">
          <input inputMode="decimal" value={balance} onChange={(e) => setBalance(e.target.value)} />
        </Field>
        <label className="check"><input type="checkbox" checked={owed} onChange={(e) => setOwed(e.target.checked)} /> This is money I owe (for example a card balance)</label>
        <Field label="Currency" hint={existing ? 'Changing it relabels amounts; nothing is converted.' : undefined}>
          <select value={currency} onChange={(e) => setCurrency(e.target.value)}>
            {currencyCodes().map((c) => <option key={c} value={c}>{c}</option>)}
          </select>
        </Field>
        <Field label="Colour"><ColorPicker value={color} onChange={setColor} /></Field>
        <Field label="Icon"><IconPicker groups={ACCOUNT_ICON_GROUPS} value={symbol} color={color} onChange={setSymbol} /></Field>
        <ErrorText message={error} />
        <button type="submit" hidden />
      </form>
    </Modal>
  )
}

function DeleteAccount({ account, onClose, onDeleted }: { account: Account; onClose: () => void; onDeleted: () => void }) {
  const { ledger } = useHousehold()
  const { busy, error, run } = useAction()
  const count = ledger.transactions.filter((t) => t.accountID === account.id).length
  const others = ledger.accounts.filter((a) => a.id !== account.id)
  const [destination, setDestination] = useState(others[0]?.id ?? '')
  const [mode, setMode] = useState<'reassign' | 'deleteTransactions'>(others.length ? 'reassign' : 'deleteTransactions')

  function confirm() {
    const to = others.find((a) => a.id === destination)
    const strategy: AccountDeleteStrategy = mode === 'reassign' && to ? { kind: 'reassign', to } : { kind: 'deleteTransactions' }
    run(() => deleteAccount(account.id, strategy), onDeleted)
  }

  if (count === 0) {
    return (
      <ConfirmDialog
        title={`Delete ${account.name}?`} message="It has no entries. This can't be undone."
        actionLabel="Delete account" busy={busy} error={error} onClose={onClose} onConfirm={confirm}
      />
    )
  }
  return (
    <Modal
      title={`Delete ${account.name}?`}
      onClose={onClose}
      footer={<>
        <button className="btn quiet" onClick={onClose} disabled={busy}>Cancel</button>
        <button className="btn danger-fill" onClick={confirm} disabled={busy || (mode === 'reassign' && !destination)}>
          {busy ? 'Working…' : 'Delete account'}
        </button>
      </>}
    >
      <p>It has {count} {count === 1 ? 'entry' : 'entries'}. What should happen to {count === 1 ? 'it' : 'them'}?</p>
      {others.length > 0 && (
        <label className="check">
          <input type="radio" checked={mode === 'reassign'} onChange={() => setMode('reassign')} /> Move them to
          <select value={destination} onChange={(e) => setDestination(e.target.value)} disabled={mode !== 'reassign'}>
            {others.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
          </select>
        </label>
      )}
      <label className="check">
        <input type="radio" checked={mode === 'deleteTransactions'} onChange={() => setMode('deleteTransactions')} /> Delete them too
      </label>
      <p className="muted small">Either way, this can't be undone.</p>
      <ErrorText message={error} />
    </Modal>
  )
}
