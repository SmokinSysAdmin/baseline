import { useRef, useState } from 'react'
import { CSVError, MAX_FILE_BYTES, readCSV } from '../../import/csv'
import type { SetupFileResult } from '../../import/setupFile'
import { downloadText } from '../../lib/download'

/**
 * "Fill in a template, then choose it": adds rows from a CSV file to a list
 * in the setup wizard, where they can still be checked and changed before
 * anything is saved. Rows with problems are listed, not added.
 */
export function SetupFileImport<Draft>({ noun, templateName, template, read, onRows }: {
  noun: [string, string]
  templateName: string
  template: string
  read: (rows: string[][]) => SetupFileResult<Draft>
  onRows: (drafts: Draft[]) => void
}) {
  const [inputKey, setInputKey] = useState(0)
  const input = useRef<HTMLInputElement>(null)
  const [message, setMessage] = useState<string | null>(null)
  const [problems, setProblems] = useState<string[]>([])

  async function choose(file: File | undefined) {
    setMessage(null); setProblems([])
    if (!file) return
    try {
      if (file.size > MAX_FILE_BYTES) throw new CSVError('This file is too large. The limit is 5 MB.')
      const result = read(readCSV(await file.text()))
      if (!result.ok) return setProblems([result.message])
      // `update` rows are already in the list, but bring something new for them (an envelope amount).
      const drafts = result.rows.flatMap((r) => ((r.status === 'new' || r.status === 'update') && r.draft ? [r.draft] : []))
      const added = result.rows.filter((r) => r.status === 'new').length
      const skipped = result.rows.filter((r) => r.status === 'exists' || r.status === 'repeat').length
      onRows(drafts)
      const count = (n: number) => `${n} ${n === 1 ? noun[0] : noun[1]}`
      setMessage(`Added ${count(added)} from ${file.name}.${skipped ? ` ${skipped} already in the list were skipped.` : ''} Check them below.`)
      setProblems(result.rows.filter((r) => r.status === 'error').map((r) => `Row ${r.row}${r.name ? ` (${r.name})` : ''}: ${r.problems.join(' ')}`))
    } catch (e) {
      setProblems([e instanceof CSVError ? e.message : "This file couldn't be read as a CSV file."])
    } finally {
      setInputKey((k) => k + 1)
    }
  }

  return (
    <div className="setup-file stack">
      <div className="row gap" style={{ flexWrap: 'wrap' }}>
        <strong className="small">Have them in a spreadsheet?</strong>
        <button type="button" className="btn quiet small" onClick={() => downloadText(templateName, template)}>Download the template</button>
        <button type="button" className="btn quiet small" onClick={() => input.current?.click()}>Import from a file</button>
        <input ref={input} key={inputKey} type="file" accept=".csv,text/csv" hidden aria-hidden
          onChange={(e) => choose(e.target.files?.[0])} />
      </div>
      <p className="muted small">Fill in the template in Excel or Google Sheets, save it as CSV, then import it here.</p>
      {message && <p className="small status-new" role="status">{message}</p>}
      {problems.length > 0 && (
        <ul className="banner mapper-problems small">
          {problems.length > 1 && <li><strong>{problems.length} rows weren't added:</strong></li>}
          {problems.map((p) => <li key={p}>{p}</li>)}
        </ul>
      )}
    </div>
  )
}
