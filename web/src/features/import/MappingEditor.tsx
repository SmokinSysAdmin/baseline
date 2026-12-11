import { Field } from '../../components/forms'
import type { DateFormat, ImportMapping } from '../../import/mapping'
import { DATE_FORMATS } from '../../import/mapping'

const FORMAT_LABELS: Record<DateFormat, string> = {
  'yyyy-MM-dd': '2026-12-04',
  'M/d/yyyy': '12/4/2026 (month first)',
  'd/M/yyyy': '4/12/2026 (day first)',
  'dd-MMM-yy': '04-Dec-26',
  'MMM d, yyyy': 'Dec 4, 2026',
}

export const BLANK_MAPPING: ImportMapping = {
  version: 1, hasHeader: true, date: 0, dateFormat: 'M/d/yyyy', description: [1],
  amount: { kind: 'single', column: 2, negate: false }, balance: null, skip: null,
}

/** Which column holds what, for a bank Baseline does not know or a layout that needs correcting. */
export function MappingEditor({ rows, mapping, onChange }: {
  rows: string[][]
  mapping: ImportMapping
  onChange: (m: ImportMapping) => void
}) {
  const width = Math.max(...rows.slice(0, 20).map((r) => r.length))
  const sample = rows[mapping.hasHeader ? 1 : 0] ?? []
  const columns = Array.from({ length: width }, (_, i) => {
    const title = mapping.hasHeader ? rows[0]?.[i]?.trim() : ''
    const example = sample[i]?.trim().slice(0, 24)
    return { value: i, label: `${title || `Column ${i + 1}`}${example ? ` — e.g. ${example}` : ''}` }
  })
  const pick = (label: string, value: number, set: (n: number) => void) => (
    <Field label={label}>
      <select value={value} onChange={(e) => set(Number(e.target.value))}>
        {columns.map((c) => <option key={c.value} value={c.value}>{c.label}</option>)}
      </select>
    </Field>
  )
  const amount = mapping.amount

  return (
    <div className="card stack">
      <label className="check">
        <input type="checkbox" checked={mapping.hasHeader} onChange={(e) => onChange({ ...mapping, hasHeader: e.target.checked })} />
        The first row holds column names
      </label>
      <div className="row" style={{ gap: 12, flexWrap: 'wrap' }}>
        {pick('Date', mapping.date, (date) => onChange({ ...mapping, date }))}
        <Field label="Dates look like">
          <select value={mapping.dateFormat} onChange={(e) => onChange({ ...mapping, dateFormat: e.target.value as DateFormat })}>
            {DATE_FORMATS.map((f) => <option key={f} value={f}>{FORMAT_LABELS[f]}</option>)}
          </select>
        </Field>
        {pick('Description', mapping.description[0], (c) => onChange({ ...mapping, description: [c] }))}
      </div>
      <div className="row" style={{ gap: 16, flexWrap: 'wrap' }}>
        <label className="check">
          <input type="radio" name="amount-kind" checked={amount.kind === 'single'}
            onChange={() => onChange({ ...mapping, amount: { kind: 'single', column: 0, negate: false } })} />
          One amount column
        </label>
        <label className="check">
          <input type="radio" name="amount-kind" checked={amount.kind === 'split'}
            onChange={() => onChange({ ...mapping, amount: { kind: 'split', debit: 0, credit: 0 } })} />
          Separate money-out and money-in columns
        </label>
      </div>
      {amount.kind === 'single' ? (
        <div className="row" style={{ gap: 12, flexWrap: 'wrap', alignItems: 'flex-end' }}>
          {pick('Amount', amount.column, (column) => onChange({ ...mapping, amount: { ...amount, column } }))}
          <label className="check">
            <input type="checkbox" checked={amount.negate}
              onChange={(e) => onChange({ ...mapping, amount: { ...amount, negate: e.target.checked } })} />
            Purchases are positive numbers in this file
          </label>
        </div>
      ) : (
        <div className="row" style={{ gap: 12, flexWrap: 'wrap' }}>
          {pick('Money out', amount.debit, (debit) => onChange({ ...mapping, amount: { ...amount, debit } }))}
          {pick('Money in', amount.credit, (credit) => onChange({ ...mapping, amount: { ...amount, credit } }))}
        </div>
      )}
    </div>
  )
}
