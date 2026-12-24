import { useState } from 'react'
import { Plus } from 'lucide-react'
import { EntryEditor } from './EntryEditor'

export function NewEntryButton() {
  const [open, setOpen] = useState(false)
  return (
    <>
      <button className="btn primary" onClick={() => setOpen(true)}><Plus size={18} aria-hidden /> New entry</button>
      {open && <EntryEditor onClose={() => setOpen(false)} />}
    </>
  )
}
