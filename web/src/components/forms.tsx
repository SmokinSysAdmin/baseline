import { useRef, useState, type ReactNode } from 'react'
import { Check } from 'lucide-react'
import { SymbolBadge } from '../lib/icons'
import { SWATCHES, type IconGroup } from '../domain/catalog'
import { describeError } from '../data/mutations'
import { useHousehold } from '../app/HouseholdContext'

export function Field({ label, children, hint }: { label: string; children: ReactNode; hint?: string }) {
  return (
    <label className="field">
      <span>{label}</span>
      {children}
      {hint && <small className="muted">{hint}</small>}
    </label>
  )
}

export function ErrorText({ message }: { message: string | null }) {
  return message ? <p className="banner error" role="alert">{message}</p> : null
}

/** Income/expense (or any two-way) choice as a segmented control. */
export function Segmented<T extends string>({ value, options, onChange, label }: {
  value: T; options: { value: T; label: string }[]; onChange: (v: T) => void; label: string
}) {
  return (
    <div className="segmented" role="radiogroup" aria-label={label}>
      {options.map((o) => (
        <button key={o.value} type="button" role="radio" aria-checked={value === o.value} aria-selected={value === o.value} onClick={() => onChange(o.value)}>
          {o.label}
        </button>
      ))}
    </div>
  )
}

export function ColorPicker({ value, onChange }: { value: string; onChange: (hex: string) => void }) {
  return (
    <div className="swatches" role="radiogroup" aria-label="Colour">
      {SWATCHES.map((hex) => (
        <button
          key={hex} type="button" role="radio" aria-checked={value.toUpperCase() === hex} aria-label={hex}
          className="swatch-btn" style={{ background: hex }} onClick={() => onChange(hex)}
        >
          {value.toUpperCase() === hex && <Check size={16} color="#fff" />}
        </button>
      ))}
    </div>
  )
}

export function IconPicker({ groups, value, color, onChange }: {
  groups: IconGroup[]; value: string; color: string; onChange: (symbol: string) => void
}) {
  return (
    <div className="icon-groups">
      {groups.map((group) => (
        <div key={group.title}>
          <div className="muted small">{group.title}</div>
          <div className="icon-grid" role="radiogroup" aria-label={group.title}>
            {group.icons.map((icon) => (
              <button
                key={icon.symbol} type="button" role="radio" aria-checked={value === icon.symbol} aria-label={icon.label}
                className={`icon-choice ${value === icon.symbol ? 'selected' : ''}`} onClick={() => onChange(icon.symbol)} title={icon.label}
              >
                <SymbolBadge symbol={icon.symbol} color={color} size={36} />
              </button>
            ))}
          </div>
        </div>
      ))}
    </div>
  )
}

/**
 * Runs a write, shows its error in words, and refreshes the ledger after.
 * `busy` guards against a second click while the first is in flight.
 */
export function useAction() {
  const { refresh } = useHousehold()
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  // A ref, not state: Enter and a click in the same tick both see it.
  const inFlight = useRef(false)
  async function run(action: () => Promise<unknown>, after?: () => void): Promise<boolean> {
    if (inFlight.current) return false
    inFlight.current = true
    setBusy(true)
    setError(null)
    try {
      await action()
      await refresh()
      after?.()
      return true
    } catch (e) {
      setError(describeError(e))
      return false
    } finally {
      inFlight.current = false
      setBusy(false)
    }
  }
  return { busy, error, setError, run }
}

/** Date and time as the browser's datetime-local input expects them, in local time. */
export function toLocalInput(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`
}

export const toDateInput = (date: Date): string => toLocalInput(date).slice(0, 10)

/** Reads a datetime-local or date value as local time. */
export function fromLocalInput(value: string): Date | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})(?:T(\d{2}):(\d{2}))?$/.exec(value)
  if (!m) return null
  return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4] ?? 12), Number(m[5] ?? 0))
}
