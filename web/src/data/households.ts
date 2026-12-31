import { useQuery } from '@tanstack/react-query'
import { supabase } from '../lib/supabase'

export interface Household {
  id: string
  name: string
  createdBy: string | null
}

/** The signed-in person's households, oldest first, as the app chooses them. */
export function useHouseholds(userID: string) {
  return useQuery({
    queryKey: ['households', userID],
    queryFn: async (): Promise<Household[]> => {
      const { data, error } = await supabase
        .from('households')
        .select('id,name,created_by')
        .order('created_at')
      if (error) throw error
      return data.map((h) => ({ id: h.id, name: h.name, createdBy: h.created_by }))
    },
  })
}
