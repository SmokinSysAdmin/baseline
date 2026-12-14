import { useState } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { signOut } from '../../auth/AuthProvider'
import { ErrorText, Field } from '../../components/forms'
import { createHousehold, describeError, joinHousehold } from '../../data/mutations'

/** For someone signed in but in no household yet: start one or join one. */
export function HouseholdChooser() {
  const client = useQueryClient()
  const [name, setName] = useState('')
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
        <p className="muted">A household is the ledger your family shares. Start one, or join one with an invite code from a family member.</p>
        <ErrorText message={error} />
        <form className="stack" onSubmit={(e) => { e.preventDefault(); attempt(() => createHousehold(name), 'Choose a name.') }}>
          <Field label="Start a household"><input value={name} onChange={(e) => setName(e.target.value)} placeholder="The Smiths" maxLength={80} /></Field>
          <button className="btn primary" disabled={busy || !name.trim()}>Create household</button>
        </form>
        <hr />
        <form className="stack" onSubmit={(e) => {
          e.preventDefault()
          attempt(() => joinHousehold(code), "That invite code isn't valid. Codes work once and expire after 7 days.")
        }}>
          <Field label="Join with an invite code"><input value={code} onChange={(e) => setCode(e.target.value)} placeholder="12 letters and numbers" maxLength={20} autoCapitalize="characters" spellCheck={false} /></Field>
          <button className="btn quiet" disabled={busy || !code.trim()}>Join household</button>
        </form>
        <button className="btn link" onClick={() => signOut()}>Sign out</button>
      </div>
    </main>
  )
}
