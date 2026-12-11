import { createContext, useContext } from 'react'
import type { Household } from '../data/households'
import type { Ledger } from '../data/ledger'

export interface HouseholdState {
  userID: string
  email: string | null
  household: Household
  households: Household[]
  chooseHousehold: (id: string) => void
  ledger: Ledger
  refresh: () => Promise<void>
}

export const HouseholdContext = createContext<HouseholdState | null>(null)

export function useHousehold(): HouseholdState {
  const state = useContext(HouseholdContext)
  if (!state) throw new Error('useHousehold outside a signed-in household')
  return state
}
