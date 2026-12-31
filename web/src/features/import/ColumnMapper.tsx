import { formatSigned } from '../../domain/money'
import { DATE_FORMATS, type DateFormat } from '../../import/mapping'
import {
  mappingFromRoles, previewRows, ROLE_LABELS, ROLES, type ColumnRole, type LayoutDraft,
} from '../../import/columns'

const FORMAT_LABELS: Record<DateFormat, string> = {
  'yyyy-MM-dd': '2026-12-04',
  'M/d/yyyy': '12/4/2026 (month first)',
  'd/M/yyyy': '4/12/2026 (day first)',
  'dd-MMM-yy': '04-Dec-26 or 04-Dec-2026',
  'MMM d, yyyy': 'Dec 4, 2026',
}

const SAMPLE_ROWS = 6
const PREVIEW_ROWS = 5
const shortDate = new Intl.DateTimeFormat(undefined, { month: 'short', day: 'numeric', year: 'numeric', timeZone: 'UTC' })

/**
 * The file as a table, with a drop-down above each column to say what it
 * holds, and below it the first lines as Baseline will read them.
 */
export function ColumnMapper({ rows, draft, currency, onChange }: {
  rows: string[][]
  draft: LayoutDraft
  currency: string
  onChange: (draft: LayoutDraft) => void
}) {
  const { roles, options } = draft
  const headers = options.hasHeader ? rows[0] ?? [] : []
  const sample = rows.slice(options.hasHeader ? 1 : 0, (options.hasHeader ? 1 : 0) + SAMPLE_ROWS)
  const result = mappingFromRoles(roles, options)
  const hasSingleAmount = roles.includes('amount')
  // Descriptions get the room; a column with nothing in it gets little.
  const weights = roles.map((role, c) => {
    if (role === 'description') return 3
    return sample.some((cells) => cells[c]?.trim()) ? 1 : 0.6
  })
  const total = weights.reduce((a, b) => a + b, 0)

  const setRole = (column: number, role: ColumnRole) => {
    const next = [...roles]
    // Date and the single amount belong to one column, so choosing them
    // again moves them rather than leaving two.
    if (role === 'date' || role === 'amount' || role === 'balance' || role === 'moneyOut' || role === 'moneyIn') {
      next.forEach((r, i) => { if (r === role) next[i] = 'ignore' })
    }
    if (role === 'amount') next.forEach((r, i) => { if (r === 'moneyOut' || r === 'moneyIn') next[i] = 'ignore' })
    if (role === 'moneyOut' || role === 'moneyIn') next.forEach((r, i) => { if (r === 'amount') next[i] = 'ignore' })
    next[column] = role
    onChange({ roles: next, options })
  }

  return (
    <div className="stack">
      <div className="mapper-options">
        <label className="check">
          <input type="checkbox" checked={options.hasHeader}
            onChange={(e) => onChange({ roles, options: { ...options, hasHeader: e.target.checked } })} />
          The first row holds column names
        </label>
        <label>
          <span className="muted small">Dates look like</span>
          <select value={options.dateFormat}
            onChange={(e) => onChange({ roles, options: { ...options, dateFormat: e.target.value as DateFormat } })}>
            {DATE_FORMATS.map((f) => <option key={f} value={f}>{FORMAT_LABELS[f]}</option>)}
          </select>
        </label>
        {hasSingleAmount && (
          <label className="check">
            <input type="checkbox" checked={options.negate}
              onChange={(e) => onChange({ roles, options: { ...options, negate: e.target.checked } })} />
            Purchases are positive numbers in this file
          </label>
        )}
      </div>

      <div className="mapper-scroll card">
        <table className="mapper">
          <colgroup>{weights.map((w, c) => <col key={c} style={{ width: `${(100 * w) / total}%` }} />)}</colgroup>
          <thead>
            <tr>
              {roles.map((role, c) => (
                <th key={c} className={`role-${role}`}>
                  <select aria-label={`What column ${c + 1} holds`} value={role}
                    onChange={(e) => setRole(c, e.target.value as ColumnRole)}>
                    {ROLES.map((r) => <option key={r} value={r}>{ROLE_LABELS[r]}</option>)}
                  </select>
                </th>
              ))}
            </tr>
            {options.hasHeader && (
              <tr className="mapper-names">
                {roles.map((role, c) => <th key={c} className={`role-${role}`}>{headers[c]?.trim() || `Column ${c + 1}`}</th>)}
              </tr>
            )}
          </thead>
          <tbody>
            {sample.map((cells, r) => (
              <tr key={r}>
                {roles.map((role, c) => <td key={c} className={`role-${role}`} title={cells[c]}>{cells[c]?.trim()}</td>)}
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      {result.ok ? (
        <div>
          <h3 className="small muted">How the first lines will read</h3>
          <table className="mapper-preview">
            <tbody>
              {previewRows(rows, result.mapping, PREVIEW_ROWS).map((p) => (
                <tr key={p.row}>
                  {p.ok ? (
                    <>
                      <td>{shortDate.format(new Date(`${p.date}T00:00:00Z`))}</td>
                      <td className="grow">{p.description}</td>
                      <td className={`amount ${p.amount < 0 ? '' : 'positive'}`}>
                        {p.amount < 0 ? '−' : '+'}{formatSigned(Math.abs(p.amount), currency)}
                      </td>
                    </>
                  ) : (
                    <td colSpan={3} className={p.quiet ? 'muted' : 'negative-text'}>Row {p.row}: {p.reason}</td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
          <p className="muted small">
            Money out shows as −, money in as +.{hasSingleAmount && <> If that's backwards, tick "Purchases are positive numbers in this file".</>}
          </p>
        </div>
      ) : (
        <ul className="banner mapper-problems">{result.problems.map((p) => <li key={p}>{p}</li>)}</ul>
      )}
    </div>
  )
}
