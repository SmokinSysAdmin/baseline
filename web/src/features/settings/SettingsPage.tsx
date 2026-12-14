import { useState } from 'react'
import { Link } from 'react-router'
import { ChevronRight } from 'lucide-react'
import { useHousehold } from '../../app/HouseholdContext'
import { PageHeader, Section } from '../../components/ui'
import { ErrorText, useAction } from '../../components/forms'
import { Modal } from '../../components/Modal'
import { ConfirmDialog } from '../../components/ConfirmDialog'
import { signOut } from '../../auth/AuthProvider'
import { createInvite, deleteMyAccount, describeError, eraseHousehold } from '../../data/mutations'
import { setPreferences, usePreferences, type Preferences } from '../../lib/preferences'
import { SymbolBadge } from '../../lib/icons'

const WEEKDAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']

export function SettingsPage() {
  const { household, households, chooseHousehold, email, ledger, userID } = useHousehold()
  const prefs = usePreferences()
  const isOwner = household.createdBy === userID
  const [invite, setInvite] = useState<string | null>(null)
  const [inviteError, setInviteError] = useState<string | null>(null)
  const [inviting, setInviting] = useState(false)
  const [danger, setDanger] = useState<'erase' | 'delete' | null>(null)
  const action = useAction()
  const [deleteError, setDeleteError] = useState<string | null>(null)
  const [deleting, setDeleting] = useState(false)

  async function makeInvite() {
    setInviting(true)
    setInviteError(null)
    try {
      setInvite(await createInvite(household.id))
    } catch (e) {
      const code = (e as { code?: string }).code
      setInviteError(code === '42501' ? 'Only the person who set up the household can invite people.' : describeError(e))
    } finally {
      setInviting(false)
    }
  }

  async function removeAccount() {
    setDeleting(true)
    setDeleteError(null)
    try {
      await deleteMyAccount()
    } catch (e) {
      setDeleteError(describeError(e))
      setDeleting(false)
    }
  }

  const link = (to: string, title: string, detail: string, symbol: string) => (
    <Link to={to} className="list-row link-row">
      <SymbolBadge symbol={symbol} color="#2F8E95" />
      <div className="grow"><div>{title}</div><div className="muted small">{detail}</div></div>
      <ChevronRight size={18} className="muted" aria-hidden />
    </Link>
  )
  const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`

  return (
    <>
      <PageHeader title="Settings" />
      <Section title="Your money">
        <div className="list card">
          {link('/settings/accounts', 'Accounts', plural(ledger.accounts.length, 'account', 'accounts'), 'banknote.fill')}
          {link('/settings/categories', 'Categories', plural(ledger.categories.length, 'category', 'categories'), 'tag.fill')}
          {link('/settings/recurring', 'Recurring', plural(ledger.rules.length, 'recurring item', 'recurring items'), 'arrow.triangle.2.circlepath')}
          {link('/settings/banks', 'Banks', 'Saved column layouts for importing bank files', 'building.columns.fill')}
          {link('/settings/import-setup', 'Import accounts & categories', 'Add many at once from a spreadsheet', 'tray')}
        </div>
        <p className="muted small">Amounts follow each account's own currency. Baseline doesn't convert between them.</p>
      </Section>

      <Section title={household.name}>
        <div className="card form">
          {households.length > 1 && (
            <label>
              Showing
              <select value={household.id} onChange={(e) => chooseHousehold(e.target.value)}>
                {households.map((h) => <option key={h.id} value={h.id}>{h.name}</option>)}
              </select>
            </label>
          )}
          <button className="btn quiet" onClick={makeInvite} disabled={inviting}>{inviting ? 'Creating…' : 'Invite a family member'}</button>
          <ErrorText message={inviteError} />
          <p className="muted small">Everyone in the household sees and edits the same ledger, here and in the iPhone app.</p>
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
          {email && <p className="muted small">Signed in as {email}</p>}
          <button className="btn quiet" onClick={() => signOut()}>Sign out of this browser</button>
        </div>
      </Section>

      <Section title="Danger zone">
        <div className="list card">
          {isOwner && (
            <button className="list-row link-row plain text-left" onClick={() => setDanger('erase')}>
              <div className="grow"><div className="negative">Erase household data</div>
                <div className="muted small">Remove every entry, account, category and budget for everyone, and start setup again.</div></div>
            </button>
          )}
          <button className="list-row link-row plain text-left" onClick={() => setDanger('delete')}>
            <div className="grow"><div className="negative">Delete my account</div>
              <div className="muted small">Permanently delete your login and every household you created, with all its data.</div></div>
          </button>
        </div>
      </Section>

      {invite && (
        <Modal title="Invite code" onClose={() => setInvite(null)} footer={<button className="btn primary" onClick={() => setInvite(null)}>Done</button>}>
          <p>Ask them to install Baseline (or open this website), sign in, choose "Join a household" and enter:</p>
          <p className="invite-code">{invite}</p>
          <p className="muted small">It works once and expires in 7 days.</p>
        </Modal>
      )}
      {danger === 'erase' && (
        <ConfirmDialog
          title="Erase household data"
          message={`This deletes every entry, account, category, budget and recurring item in “${household.name}” for every family member. Members stay in the household. This can't be undone.`}
          actionLabel="Erase everything"
          typeToConfirm={{ prompt: "Type the household's name to confirm", expected: household.name }}
          busy={action.busy} error={action.error}
          onClose={() => setDanger(null)}
          onConfirm={(typed) => action.run(() => eraseHousehold(household.id, typed), () => setDanger(null))}
        />
      )}
      {danger === 'delete' && (
        <ConfirmDialog
          title="Delete my account"
          message="This permanently deletes your login and every household you created, including everything recorded in them for every member. Households you only joined keep their data. This can't be undone."
          actionLabel="Delete my account"
          typeToConfirm={{ prompt: 'Type DELETE to confirm', expected: 'DELETE' }}
          busy={deleting} error={deleteError}
          onClose={() => setDanger(null)}
          onConfirm={removeAccount}
        />
      )}
    </>
  )
}
