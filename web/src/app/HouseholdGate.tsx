import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useHouseholds } from '../data/households'
import { useLedger, useRefreshLedger } from '../data/ledger'
import { signOut } from '../auth/AuthProvider'
import { HouseholdContext } from './HouseholdContext'
import { HouseholdChooser } from '../features/household/HouseholdChooser'
import { SetupWizard } from '../features/household/SetupWizard'
import { postDue } from '../data/mutations'

const CHOICE_KEY = 'baseline.household'

const storedChoice = (): string | null => {
  try { return localStorage.getItem(CHOICE_KEY) } catch { return null }
}

/** Finds the household to show and loads its ledger before rendering the app. */
export function HouseholdGate({ userID, email, children }: { userID: string; email: string | null; children: ReactNode }) {
  const households = useHouseholds(userID)
  const [choice, setChoice] = useState<string | null>(storedChoice)

  if (households.isPending) return <Splash text="Opening your household…" />
  if (households.isError) return <Problem text="Couldn't reach Baseline. Check your connection." retry={() => households.refetch()} />

  const list = households.data
  const household = list.find((h) => h.id === choice) ?? list[0]
  if (!household) return <HouseholdChooser />

  const choose = (id: string) => {
    try { localStorage.setItem(CHOICE_KEY, id) } catch { /* this visit only */ }
    setChoice(id)
  }

  return (
    // Keyed so switching household starts fresh, including posting its bills.
    <LedgerLoader key={household.id} userID={userID} email={email} household={household} households={list} choose={choose}>
      {children}
    </LedgerLoader>
  )
}

function LedgerLoader(props: {
  userID: string; email: string | null
  household: { id: string; name: string; createdBy: string | null }
  households: { id: string; name: string; createdBy: string | null }[]
  choose: (id: string) => void
  children: ReactNode
}) {
  const ledger = useLedger(props.household.id)
  const refresh = useRefreshLedger(props.household.id)
  const postAttempts = useRef(0)
  const isSetUp = (ledger.data?.accounts.length ?? 0) > 0

  // Post recurring items that have fallen due, once per visit, as the phones
  // do when the app opens. A phone posting the same bill writes the same row.
  // A failed attempt is retried with the next refresh, a few times at most.
  useEffect(() => {
    if (!ledger.data || !isSetUp || postAttempts.current < 0 || postAttempts.current >= 3) return
    postAttempts.current += 1
    postDue(props.household.id, ledger.data)
      .then((count) => {
        postAttempts.current = -1
        return count > 0 ? refresh() : undefined
      })
      .catch(() => undefined)
  }, [ledger.data, isSetUp, props.household.id, refresh])

  if (ledger.isPending) return <Splash text="Loading your ledger…" />
  if (ledger.isError) return <Problem text="Couldn't load your ledger. Check your connection." retry={() => ledger.refetch()} />

  const state = {
    userID: props.userID, email: props.email, household: props.household, households: props.households,
    chooseHousehold: props.choose, ledger: ledger.data, refresh,
  }

  if (!isSetUp) {
    const isOwner = props.household.createdBy === props.userID
    return isOwner
      ? <HouseholdContext.Provider value={state}><SetupWizard /></HouseholdContext.Provider>
      : <Problem text={`${props.household.name} isn't set up yet. Once the person who created it finishes setup, its ledger appears here.`} retry={() => ledger.refetch()} />
  }

  return (
    <HouseholdContext.Provider
      value={state}
    >
      {props.children}
    </HouseholdContext.Provider>
  )
}

export function Splash({ text }: { text: string }) {
  return <main className="center"><p className="muted" role="status">{text}</p></main>
}

function Problem({ text, retry }: { text: string; retry: () => void }) {
  return (
    <main className="center">
      <div className="card narrow">
        <p>{text}</p>
        <div className="row gap">
          <button className="btn primary" onClick={retry}>Try again</button>
          <button className="btn quiet" onClick={() => signOut()}>Sign out</button>
        </div>
      </div>
    </main>
  )
}
