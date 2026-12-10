import { useState } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { signOut } from '../../auth/AuthProvider'
import { ErrorText, Field } from '../../components/forms'
import { describeError, joinHousehold } from '../../data/mutations'

/**
 * For someone signed in but in no household yet. Households are started in
 * the iPhone app; the website only joins one, with an invite code from its
 * owner. (This is a convenience, not the security boundary: row-level
 * security already keeps every household private, and who may sign up at all
 * is the sign-up allow-list's job.)
 */
export function HouseholdChooser() {
  const client = useQueryClient()
  const [code, setCode] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  async function attempt(action: () => Promise<string | null>, nullMessage: string) {
    setBusy(true)
    setError(null)
    try {
      const id = await action()
      if (!id) setError(nullMessage)
      else await client.invalidateQueries({ queryKey: ['households'] })
    } catch (e) {
      setError(describeError(e))
    } finally {
      setBusy(false)
    }
  }

  return (
    <main className="center">
      <div className="card narrow stack">
        <h1>Welcome to Baseline</h1>
        <p className="muted">
          This account isn't part of a household yet. Households are set up in the Baseline iPhone app.
          If you use the app, sign in here with the same Apple or Google account. If someone in your family
          set it up, ask them for an invite code (Settings, then Invite a family member).
        </p>
        <ErrorText message={error} />
        <form className="stack" onSubmit={(e) => {
          e.preventDefault()
          attempt(() => joinHousehold(code), "That invite code isn't valid. Codes work once and expire after 7 days.")
        }}>
          <Field label="Join with an invite code"><input value={code} onChange={(e) => setCode(e.target.value)} placeholder="12 letters and numbers" maxLength={20} autoCapitalize="characters" spellCheck={false} /></Field>
          <button className="btn primary" disabled={busy || !code.trim()}>Join household</button>
        </form>
        <button className="btn link" onClick={() => signOut()}>Sign out</button>
      </div>
    </main>
  )
}
