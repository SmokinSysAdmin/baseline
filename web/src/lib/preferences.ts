import { useSyncExternalStore } from 'react'

// Per-browser preferences, like the per-phone settings in the app. Storage
// can be unavailable (private windows), so every access tolerates failure.

export interface Preferences {
  theme: 'system' | 'dark' | 'light'
  /** 1 = Sunday … 7 = Saturday, as in Foundation. */
  firstWeekday: number
}

const KEY = 'baseline.preferences'
const DEFAULTS: Preferences = { theme: 'system', firstWeekday: 1 }
const listeners = new Set<() => void>()

function read(): Preferences {
  try {
    const raw = localStorage.getItem(KEY)
    return raw ? { ...DEFAULTS, ...JSON.parse(raw) } : DEFAULTS
  } catch {
    return DEFAULTS
  }
}

let current = read()

export function setPreferences(change: Partial<Preferences>) {
  current = { ...current, ...change }
  try {
    localStorage.setItem(KEY, JSON.stringify(current))
  } catch {
    // Kept for this visit only.
  }
  applyTheme(current.theme)
  listeners.forEach((l) => l())
}

export function applyTheme(theme: Preferences['theme']) {
  if (theme === 'system') document.documentElement.removeAttribute('data-theme')
  else document.documentElement.setAttribute('data-theme', theme)
}

export function usePreferences(): Preferences {
  return useSyncExternalStore(
    (l) => { listeners.add(l); return () => listeners.delete(l) },
    () => current,
  )
}

export const initialPreferences = () => current
