import { useState } from 'react'
import { useHousehold } from '../../app/HouseholdContext'
import { Modal } from '../../components/Modal'
import { ConfirmDialog } from '../../components/ConfirmDialog'
import { ColorPicker, ErrorText, Field, useAction } from '../../components/forms'
import { createBudget, deleteBudget, setBudgetActive, updateBudget } from '../../data/mutations'
import { monthOf } from '../../domain/calendar'
import { DEFAULT_SWATCH } from '../../domain/catalog'
import { parseAmount, toInput } from '../../domain/money'
import type { Budget, MonthKey } from '../../domain/types'
import { SymbolBadge } from '../../lib/icons'

const toMonthInput = (m: MonthKey) => `${m.year}-${String(m.month).padStart(2, '0')}`
const fromMonthInput = (v: string): MonthKey | null => {
  const m = /^(\d{4})-(\d{2})$/.exec(v)
  return m ? { year: Number(m[1]), month: Number(m[2]) } : null
}

export function BudgetEditor({ existing, onClose }: { existing?: Budget; onClose: () => void }) {
  const { household, ledger } = useHousehold()
  const { busy, error, setError, run } = useAction()
  const [name, setName] = useState(existing?.name ?? '')
  const [start, setStart] = useState(() => toMonthInput(existing?.startMonth ?? monthOf(new Date())))
  const [repeats, setRepeats] = useState(existing?.repeatsMonthly ?? true)
  const [end, setEnd] = useState(existing?.endMonth ? toMonthInput(existing.endMonth) : '')
  const [total, setTotal] = useState(existing?.totalLimit != null ? toInput(existing.totalLimit) : '')
  const [color, setColor] = useState(existing?.colorHex ?? DEFAULT_SWATCH)
  const [limits, setLimits] = useState<Record<string, string>>(() =>
    Object.fromEntries((existing?.limits ?? []).filter((l) => l.categoryID).map((l) => [l.categoryID!, toInput(l.limit)])))
  const [deleting, setDeleting] = useState(false)
  const categories = ledger.categories.filter((c) => c.kind !== 'income' && (!c.isArchived || c.id in limits))

  function save() {
    const startMonth = fromMonthInput(start)
    if (!startMonth) return setError('Choose a start month.')
    const parsed = Object.entries(limits).filter(([, v]) => v.trim() !== '').map(([categoryID, v]) => ({ categoryID, limit: parseAmount(v) }))
    if (parsed.some((l) => l.limit === null)) return setError('Enter each limit as an amount, like 400.00.')
    const totalLimit = total.trim() ? parseAmount(total) : null
    if (total.trim() && totalLimit === null) return setError('Enter the overall limit as an amount, or leave it empty.')
    const draft = {
      name, startMonth, endMonth: repeats && end ? fromMonthInput(end) : null, repeatsMonthly: repeats,
      totalLimit, colorHex: color, limits: parsed.map((l) => ({ categoryID: l.categoryID, limit: l.limit! })),
    }
    run(() => (existing ? updateBudget(household.id, existing.id, draft) : createBudget(household.id, draft)), onClose)
  }

  if (deleting && existing) {
    return (
      <ConfirmDialog
        title={`Delete ${existing.name}?`} message="The budget and its limits are removed for everyone. Your entries aren't touched."
        actionLabel="Delete budget" busy={busy} error={error} onClose={() => setDeleting(false)}
        onConfirm={() => run(() => deleteBudget(household.id, existing.id), onClose)}
      />
    )
  }

  return (
    <Modal
      title={existing ? 'Edit budget' : 'New budget'}
      onClose={onClose}
      footer={<>
        {existing && <>
          <button className="btn quiet" disabled={busy}
            onClick={() => run(() => setBudgetActive(household.id, existing.id, !existing.isActive), onClose)}>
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
        <Field label="Name"><input value={name} onChange={(e) => setName(e.target.value)} autoFocus maxLength={80} placeholder="Monthly spending" /></Field>
        <div className="row gap wrap">
          <Field label={repeats ? 'Starts' : 'Month'}><input type="month" value={start} onChange={(e) => setStart(e.target.value)} /></Field>
          {repeats && <Field label="Ends (optional)"><input type="month" value={end} onChange={(e) => setEnd(e.target.value)} /></Field>}
        </div>
        <label className="check"><input type="checkbox" checked={repeats} onChange={(e) => setRepeats(e.target.checked)} /> Repeat every month</label>
        <Field label="Overall limit (optional)" hint="Leave empty to use the sum of the category limits.">
          <input inputMode="decimal" value={total} onChange={(e) => setTotal(e.target.value)} placeholder="Sum of limits" />
        </Field>
        <fieldset className="limits">
          <legend>Monthly limit per category</legend>
          {categories.map((c) => (
            <label key={c.id} className="limit-row">
              <SymbolBadge symbol={c.symbolName} color={c.colorHex} size={28} />
              <span className="grow">{c.name}</span>
              <input inputMode="decimal" value={limits[c.id] ?? ''} placeholder="No limit" aria-label={`${c.name} limit`}
                onChange={(e) => setLimits({ ...limits, [c.id]: e.target.value })} />
            </label>
          ))}
        </fieldset>
        <Field label="Colour"><ColorPicker value={color} onChange={setColor} /></Field>
        <ErrorText message={error} />
        <button type="submit" hidden />
      </form>
    </Modal>
  )
}
