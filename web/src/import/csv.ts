// A small RFC 4180 reader for bank exports. Banks differ in the details, so it
// accepts all of them: a leading byte-order mark, CRLF or LF line ends, quoted
// fields with doubled quotes and embedded commas or line breaks, and a missing
// final newline. Rows of nothing but empty cells (RCU pads its file with dozens)
// are dropped. The iPhone app's `CSVReader` mirrors this exactly.

export const MAX_FILE_BYTES = 5 * 1024 * 1024
export const MAX_ROWS = 20_000
/** Matches the highest column a saved layout may name (mapping.ts). */
export const MAX_COLUMNS = 100

export class CSVError extends Error {}

export function readCSV(text: string): string[][] {
  if (text.length > MAX_FILE_BYTES) throw new CSVError('This file is too large. The limit is 5 MB.')
  const source = text.charCodeAt(0) === 0xfeff ? text.slice(1) : text
  const rows: string[][] = []
  let row: string[] = []
  let field = ''
  let quoted = false
  let i = 0

  const endField = () => {
    if (row.length >= MAX_COLUMNS) throw new CSVError(`A row in this file has more than ${MAX_COLUMNS} columns.`)
    row.push(field)
    field = ''
  }
  const endRow = () => {
    endField()
    if (row.some((cell) => cell.trim() !== '')) {
      if (rows.length >= MAX_ROWS) throw new CSVError(`This file has more than ${MAX_ROWS.toLocaleString()} rows.`)
      rows.push(row)
    }
    row = []
  }

  while (i < source.length) {
    const ch = source[i]
    if (quoted) {
      if (ch === '"') {
        if (source[i + 1] === '"') {
          field += '"'
          i += 2
          continue
        }
        quoted = false
      } else {
        field += ch
      }
      i += 1
      continue
    }
    if (ch === '"' && field.trim() === '') {
      field = ''
      quoted = true
    } else if (ch === ',') {
      endField()
    } else if (ch === '\r' || ch === '\n') {
      endRow()
      if (ch === '\r' && source[i + 1] === '\n') i += 1
    } else {
      field += ch
    }
    i += 1
  }
  if (quoted) throw new CSVError('This file ends in the middle of a quoted value.')
  if (field !== '' || row.length > 0) endRow()
  return rows
}
