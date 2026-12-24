import { useState } from 'react'
import { Modal } from './Modal'
import { ErrorText } from './forms'

/**
 * Confirms an irreversible action. With `typeToConfirm`, the button stays
 * off until that exact phrase is typed (case and outer spaces ignored).
 */
export function ConfirmDialog({ title, message, actionLabel, onConfirm, onClose, typeToConfirm, busy, error }: {
  title: string
  message: string
  actionLabel: string
  onConfirm: (typed: string) => void
  onClose: () => void
  typeToConfirm?: { prompt: string; expected: string }
  busy?: boolean
  error?: string | null
}) {
  const [typed, setTyped] = useState('')
  const matches = !typeToConfirm
    || (typeToConfirm.expected.trim() !== '' && typed.trim().toLowerCase() === typeToConfirm.expected.trim().toLowerCase())
  return (
    <Modal
      title={title}
      onClose={() => { if (!busy) onClose() }}
      footer={
        <>
          <button className="btn quiet" onClick={onClose} disabled={busy}>Cancel</button>
          <button className="btn danger-fill" onClick={() => onConfirm(typed)} disabled={!matches || busy}>
            {busy ? 'Working…' : actionLabel}
          </button>
        </>
      }
    >
      <p>{message}</p>
      <ErrorText message={error ?? null} />
      {typeToConfirm && (
        <label className="field">
          <span>{typeToConfirm.prompt}</span>
          <input value={typed} onChange={(e) => setTyped(e.target.value)} autoComplete="off" autoCapitalize="none" spellCheck={false} />
        </label>
      )}
    </Modal>
  )
}
