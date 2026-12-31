import { useState } from 'react'
import { signInWith, type Provider } from './AuthProvider'

export function SignInPage() {
  const [busy, setBusy] = useState<Provider | null>(null)
  const [error, setError] = useState<string | null>(null)

  async function start(provider: Provider) {
    setBusy(provider)
    setError(null)
    try {
      await signInWith(provider)
    } catch {
      setError("Sign-in didn't start. Check your connection and try again.")
      setBusy(null)
    }
  }

  return (
    <main className="signin">
      <div className="signin-card">
        <img src="/icon.png" alt="" width={72} height={72} className="signin-icon" />
        <h1>Baseline</h1>
        <p className="muted">Your family's budget, on the web. Sign in with the same account you use on your iPhone.</p>
        {error && <p className="banner error" role="alert">{error}</p>}
        <button className="btn apple" onClick={() => start('apple')} disabled={busy !== null}>
          {busy === 'apple' ? 'Opening Apple…' : 'Sign in with Apple'}
        </button>
        <button className="btn google" onClick={() => start('google')} disabled={busy !== null}>
          {busy === 'google' ? 'Opening Google…' : 'Sign in with Google'}
        </button>
      </div>
    </main>
  )
}
