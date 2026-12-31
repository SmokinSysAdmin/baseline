import { useState, type MouseEvent } from 'react'
import { Amount } from '../../components/ui'
import type { Category } from '../../domain/types'
import { categoryAllows } from '../../domain/types'
import { formatDate } from '../../lib/format'
import type { ReviewLine } from '../../import/review'
import { applyCategory, applyInclude, applyTransfer, bankDate, kindOf, rangeBetween, setLine } from '../../import/review'

const TRANSFER = '__transfer__'

/**
 * Every line of the file, ready to import. Tick lines (shift-click ticks a
 * range), then give all the ticked lines one category, mark them as
 * transfers, or leave them out, in one action.
 */
export function ReviewTable({ rows, onChange, categories, currency }: {
  rows: ReviewLine[]
  onChange: (rows: ReviewLine[]) => void
  categories: Category[]
  currency: string
}) {
  const [selected, setSelected] = useState<Set<string>>(new Set())
  const [anchor, setAnchor] = useState<string | null>(null)
  const [onlyUnsorted, setOnlyUnsorted] = useState(false)
  const [notice, setNotice] = useState<string | null>(null)

  const selectable = rows.filter((r) => !r.duplicate)
  const visible = onlyUnsorted ? rows.filter((r) => !r.duplicate && r.include && !r.transfer && !r.categoryID) : rows
  const visibleSelectable = visible.filter((r) => !r.duplicate).map((r) => r.line.fingerprint)
  const allTicked = visibleSelectable.length > 0 && visibleSelectable.every((f) => selected.has(f))

  function tick(fingerprint: string, event: MouseEvent<HTMLInputElement>) {
    const next = new Set(selected)
    const on = !selected.has(fingerprint)
    const span = event.shiftKey && anchor ? rangeBetween(visible, anchor, fingerprint) : [fingerprint]
    for (const f of span) if (on) next.add(f); else next.delete(f)
    setSelected(next)
    setAnchor(fingerprint)
  }

  function tickAll() {
    setSelected(allTicked ? new Set() : new Set(visibleSelectable))
  }

  // Bulk actions only touch ticked lines that are on screen, and clear the
  // ticks afterwards, so a line hidden by the filter is never changed unseen.
  const ticked = () => new Set(visibleSelectable.filter((f) => selected.has(f)))
  const finish = (next: ReviewLine[]) => { onChange(next); setSelected(new Set()); setAnchor(null) }

  function bulk(choice: string) {
    if (!choice) return
    if (choice === TRANSFER) {
      finish(applyTransfer(rows, ticked(), true))
      setNotice(null)
      return
    }
    const category = categories.find((c) => c.id === choice)
    if (!category) return
    const result = applyCategory(rows, ticked(), category)
    finish(result.rows)
    setNotice(result.notApplied
      ? `${result.notApplied} ticked ${result.notApplied === 1 ? 'line is' : 'lines are'} money ${category.kind === 'income' ? 'out' : 'in'}, so ${category.name} was not applied to ${result.notApplied === 1 ? 'it' : 'them'}.`
      : null)
  }

  return (
    <div className="stack">
      <div className="toolbar card">
        <span><strong>{ticked().size}</strong> ticked <span className="muted small">(shift-click to tick a range)</span></span>
        <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
          <select aria-label="Set category for ticked lines" value="" disabled={ticked().size === 0} onChange={(e) => bulk(e.target.value)}>
            <option value="">Set category…</option>
            <option value={TRANSFER}>Transfer (between my accounts)</option>
            {categories.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
          </select>
          <button className="btn quiet" disabled={ticked().size === 0} onClick={() => finish(applyInclude(rows, ticked(), false))}>Leave out</button>
          <button className="btn quiet" disabled={ticked().size === 0} onClick={() => finish(applyInclude(rows, ticked(), true))}>Include</button>
          <label className="check small">
            <input type="checkbox" checked={onlyUnsorted} onChange={(e) => setOnlyUnsorted(e.target.checked)} />
            Only lines with no category
          </label>
        </div>
      </div>
      {notice && <p className="banner" role="status">{notice}</p>}

      <div className="card import-table" role="table" aria-label="Lines to import">
        <div className="import-row import-head" role="row">
          <span role="columnheader">
            <input type="checkbox" aria-label="Tick every line shown" checked={allTicked} onChange={tickAll} disabled={selectable.length === 0} />
          </span>
          <span role="columnheader">Date</span>
          <span role="columnheader">Description</span>
          <span role="columnheader" className="text-right">Amount</span>
          <span role="columnheader">Category</span>
        </div>
        {visible.map((r) => {
          const f = r.line.fingerprint
          const kind = kindOf(r)
          const allowed = categories.filter((c) => categoryAllows(c.kind, kindOf({ line: r.line, transfer: false })))
          return (
            <div key={f} role="row" className={`import-row ${r.duplicate || !r.include ? 'muted' : ''}`}>
              <span role="cell">
                <input type="checkbox" aria-label={`Tick ${r.line.description}`} checked={selected.has(f)}
                  disabled={r.duplicate} onClick={(e) => tick(f, e)} readOnly />
              </span>
              <span role="cell">{formatDate(bankDate(r.line.date))}</span>
              <span role="cell" className="grow" title={r.line.description}>
                {r.line.description}
                {r.duplicate && <span className="pill">Already imported</span>}
                {!r.duplicate && !r.include && <span className="pill">Left out</span>}
              </span>
              <span role="cell" className="text-right"><Amount value={Math.abs(r.line.amount)} kind={kind} currency={currency} plus /></span>
              <span role="cell">
                {r.duplicate ? null : (
                  <select
                    aria-label={`Category for ${r.line.description}`}
                    value={r.transfer ? TRANSFER : r.categoryID ?? ''}
                    onChange={(e) => onChange(setLine(rows, f, e.target.value === TRANSFER
                      ? { transfer: true, include: true }
                      : { transfer: false, categoryID: e.target.value || null, include: true }))}
                  >
                    <option value="">No category</option>
                    <option value={TRANSFER}>Transfer</option>
                    {allowed.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
                  </select>
                )}
              </span>
            </div>
          )
        })}
      </div>
    </div>
  )
}
