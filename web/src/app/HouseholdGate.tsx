import { useState, type ReactNode } from 'react'
import { useHouseholds } from '../data/households'
import { useLedger, useRefreshLedger } from '../data/ledger'
import { signOut } from '../auth/AuthProvider'
import { HouseholdContext } from './HouseholdContext'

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
  if (!household) {
    return (
      <Problem
        text="You're not in a household yet. Open Baseline on your iPhone to create one, or to join one with an invite code."
        retry={() => households.refetch()}
      />
    )
  }

  const choose = (id: string) => {
    try { localStorage.setItem(CHOICE_KEY, id) } catch { /* this visit only */ }
    setChoice(id)
  }

  return (
    <LedgerLoader userID={userID} email={email} household={household} households={list} choose={choose}>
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

  if (ledger.isPending) return <Splash text="Loading your ledger…" />
  if (ledger.isError) return <Problem text="Couldn't load your ledger. Check your connection." retry={() => ledger.refetch()} />

  return (
    <HouseholdContext.Provider
      value={{
        userID: props.userID, email: props.email, household: props.household, households: props.households,
        chooseHousehold: props.choose, ledger: ledger.data, refresh,
      }}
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
