import { useState } from 'react'
import { Link } from 'react-router'
import { Plus } from 'lucide-react'
import { useHousehold } from '../../app/HouseholdContext'
import { PageHeader, Section } from '../../components/ui'
import type { Category, CategoryKind } from '../../domain/types'
import { SymbolBadge } from '../../lib/icons'
import { CategoryEditor } from './CategoryEditor'

const GROUPS: { kind: CategoryKind; title: string }[] = [
  { kind: 'expense', title: 'Spending' }, { kind: 'income', title: 'Income' }, { kind: 'both', title: 'Either' },
]

export function CategoriesPage() {
  const { ledger } = useHousehold()
  const [editing, setEditing] = useState<Category | 'new' | null>(null)
  const counts = new Map<string, number>()
  for (const t of ledger.transactions) if (t.categoryID) counts.set(t.categoryID, (counts.get(t.categoryID) ?? 0) + 1)

  const row = (c: Category) => (
    <button key={c.id} className="list-row link-row plain" onClick={() => setEditing(c)}>
      <SymbolBadge symbol={c.symbolName} color={c.colorHex} />
      <span className="grow">{c.name}{c.isArchived && <span className="muted small"> · hidden</span>}</span>
      <span className="muted small">{counts.get(c.id) ?? 0}</span>
    </button>
  )

  return (
    <>
      <PageHeader
        title="Categories"
        actions={<>
          <Link to="/settings" className="btn quiet">Back</Link>
          <Link to="/settings/import-setup" className="btn quiet">Import from a file</Link>
          <button className="btn primary" onClick={() => setEditing('new')}><Plus size={18} aria-hidden /> New category</button>
        </>}
      />
      {GROUPS.map(({ kind, title }) => {
        const list = ledger.categories.filter((c) => c.kind === kind)
        return list.length === 0 ? null : (
          <Section key={kind} title={title}><div className="list card">{list.map(row)}</div></Section>
        )
      })}
      {editing && <CategoryEditor existing={editing === 'new' ? undefined : editing} onClose={() => setEditing(null)} />}
    </>
  )
}
