import { useState } from 'react'
import { useHousehold } from '../../app/HouseholdContext'
import { Modal } from '../../components/Modal'
import { ColorPicker, ErrorText, Field, IconPicker, Segmented, useAction } from '../../components/forms'
import { createCategory, deleteCategory, setCategoryArchived, updateCategory } from '../../data/mutations'
import { CATEGORY_ICON_GROUPS, DEFAULT_SWATCH } from '../../domain/catalog'
import type { Category, CategoryKind } from '../../domain/types'

export function CategoryEditor({ existing, onClose }: { existing?: Category; onClose: () => void }) {
  const { household, ledger } = useHousehold()
  const { busy, error, run } = useAction()
  const [name, setName] = useState(existing?.name ?? '')
  const [kind, setKind] = useState<CategoryKind>(existing?.kind ?? 'expense')
  const [symbol, setSymbol] = useState(existing?.symbolName ?? 'tag.fill')
  const [color, setColor] = useState(existing?.colorHex ?? DEFAULT_SWATCH)
  const [deleting, setDeleting] = useState(false)

  function save() {
    const draft = {
      name, kind, symbolName: symbol, colorHex: color,
      sortIndex: existing?.sortIndex ?? Math.max(0, ...ledger.categories.filter((c) => !c.isSystem).map((c) => c.sortIndex + 1)),
    }
    run(() => (existing ? updateCategory(household.id, existing.id, draft) : createCategory(household.id, draft)), onClose)
  }

  if (deleting && existing) return <DeleteCategory category={existing} onClose={() => setDeleting(false)} onDeleted={onClose} />

  return (
    <Modal
      title={existing ? 'Edit category' : 'New category'}
      onClose={onClose}
      footer={<>
        {existing && !existing.isSystem && <>
          <button className="btn quiet" disabled={busy}
            onClick={() => run(() => setCategoryArchived(household.id, existing.id, !existing.isArchived), onClose)}>
            {existing.isArchived ? 'Show' : 'Hide'}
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
        <Segmented label="Used for" value={kind} onChange={setKind}
          options={[{ value: 'expense', label: 'Spending' }, { value: 'income', label: 'Income' }, { value: 'both', label: 'Either' }]} />
        {existing?.isSystem && <p className="muted small">Entries fall back to this category when theirs is deleted, so it can be renamed but not deleted.</p>}
        <Field label="Colour"><ColorPicker value={color} onChange={setColor} /></Field>
        <Field label="Icon"><IconPicker groups={CATEGORY_ICON_GROUPS} value={symbol} color={color} onChange={setSymbol} /></Field>
        <ErrorText message={error} />
        <button type="submit" hidden />
      </form>
    </Modal>
  )
}

function DeleteCategory({ category, onClose, onDeleted }: { category: Category; onClose: () => void; onDeleted: () => void }) {
  const { ledger } = useHousehold()
  const { busy, error, run } = useAction()
  const count = ledger.transactions.filter((t) => t.categoryID === category.id).length
  const others = ledger.categories.filter((c) => c.id !== category.id)
  const fallback = others.find((c) => c.isSystem)
  const [destination, setDestination] = useState(fallback?.id ?? others[0]?.id ?? '')

  return (
    <Modal
      title={`Delete ${category.name}?`}
      onClose={onClose}
      footer={<>
        <button className="btn quiet" onClick={onClose} disabled={busy}>Cancel</button>
        <button className="btn danger-fill" disabled={busy}
          onClick={() => run(() => deleteCategory(ledger, category.id, destination || null), onDeleted)}>
          {busy ? 'Working…' : 'Delete category'}
        </button>
      </>}
    >
      {count > 0 ? (
        <label className="field">
          <span>Move its {count} {count === 1 ? 'entry' : 'entries'} and recurring items to</span>
          <select value={destination} onChange={(e) => setDestination(e.target.value)}>
            {others.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
          </select>
        </label>
      ) : (
        <p>It isn't used by any entries.</p>
      )}
      <p className="muted small">Budget limits for this category are removed. This can't be undone.</p>
      <ErrorText message={error} />
    </Modal>
  )
}
