import { useState } from 'react'
import { Link } from 'react-router'
import { Plus } from 'lucide-react'
import { useHousehold } from '../../app/HouseholdContext'
import { Balance, PageHeader, Section } from '../../components/ui'
import { balanceOf } from '../../domain/calculators'
import type { Account } from '../../domain/types'
import { SymbolBadge } from '../../lib/icons'
import { AccountEditor } from './AccountEditor'

export function AccountsPage() {
  const { ledger } = useHousehold()
  const [editing, setEditing] = useState<Account | 'new' | null>(null)
  const active = ledger.accounts.filter((a) => !a.isArchived)
  const archived = ledger.accounts.filter((a) => a.isArchived)

  const row = (a: Account) => (
    <button key={a.id} className="list-row link-row plain" onClick={() => setEditing(a)}>
      <SymbolBadge symbol={a.symbolName} color={a.colorHex} />
      <div className="grow">
        <div>{a.name}</div>
        <div className="muted small">{a.kind === 'card' ? 'Card' : 'Cash'} · {a.currencyCode}</div>
      </div>
      <Balance value={balanceOf(a, ledger.transactions)} currency={a.currencyCode} />
    </button>
  )

  return (
    <>
      <PageHeader
        title="Accounts"
        actions={<>
          <Link to="/settings" className="btn quiet">Back</Link>
          <Link to="/settings/import-setup" className="btn quiet">Import from a file</Link>
          <button className="btn primary" onClick={() => setEditing('new')}><Plus size={18} aria-hidden /> New account</button>
        </>}
      />
      <div className="list card">{active.map(row)}</div>
      {archived.length > 0 && (
        <Section title="Archived">
          <p className="muted small">Hidden from pickers. Their balances still count towards net worth.</p>
          <div className="list card">{archived.map(row)}</div>
        </Section>
      )}
      {editing && <AccountEditor existing={editing === 'new' ? undefined : editing} onClose={() => setEditing(null)} />}
    </>
  )
}
