import { useHousehold } from '../../app/HouseholdContext'
import { PageHeader, Section } from '../../components/ui'
import { signOut } from '../../auth/AuthProvider'
import { setPreferences, usePreferences, type Preferences } from '../../lib/preferences'

const WEEKDAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']

export function SettingsPage() {
  const { household, households, chooseHousehold, email } = useHousehold()
  const prefs = usePreferences()

  return (
    <>
      <PageHeader title="Settings" />
      <Section title="Household">
        <div className="card form">
          {households.length > 1 ? (
            <label>
              Showing
              <select value={household.id} onChange={(e) => chooseHousehold(e.target.value)}>
                {households.map((h) => <option key={h.id} value={h.id}>{h.name}</option>)}
              </select>
            </label>
          ) : (
            <p><strong>{household.name}</strong></p>
          )}
        </div>
      </Section>

      <Section title="This browser">
        <div className="card form">
          <label>
            Appearance
            <select value={prefs.theme} onChange={(e) => setPreferences({ theme: e.target.value as Preferences['theme'] })}>
              <option value="system">Match the system</option>
              <option value="dark">Dark</option>
              <option value="light">Light</option>
            </select>
          </label>
          <label>
            Weeks start on
            <select value={prefs.firstWeekday} onChange={(e) => setPreferences({ firstWeekday: Number(e.target.value) })}>
              {WEEKDAYS.map((d, i) => <option key={d} value={i + 1}>{d}</option>)}
            </select>
          </label>
        </div>
      </Section>

      <Section title="Account">
        <div className="card form">
          {email && <p className="muted">Signed in as {email}</p>}
          <button className="btn quiet" onClick={() => signOut()}>Sign out of this browser</button>
        </div>
      </Section>
    </>
  )
}
