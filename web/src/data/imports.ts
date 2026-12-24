import type { PostgrestError } from '@supabase/supabase-js'
import { supabase } from '../lib/supabase'
import { UserFacingError } from './mutations'
import type { ImportMapping } from '../import/mapping'
import { decodeMapping } from '../import/mapping'
import type { ImportRow } from '../import/review'

// Saving an import, and the household's saved bank layouts. Writes go to
// Supabase as the signed-in person, so row-level security applies.

export interface ImportProfile {
  id: string
  name: string
  headerSignature: string
  mapping: ImportMapping
  accountID: string | null
}

interface ProfileRow {
  id: string; name: string; header_signature: string; mapping: unknown; account_id: string | null
}

async function run<T>(request: PromiseLike<{ data: T; error: PostgrestError | null }>): Promise<T> {
  const { data, error } = await request
  if (error) throw error
  return data
}

/** The household's banks, by name. One whose mapping no longer reads is skipped rather than trusted. */
export async function loadProfiles(householdID: string): Promise<ImportProfile[]> {
  const rows = await run(supabase.from('import_profiles')
    .select('id,name,header_signature,mapping,account_id').eq('household_id', householdID))
  return (rows as ProfileRow[])
    .flatMap((r) => {
      const mapping = decodeMapping(r.mapping)
      return mapping ? [{ id: r.id, name: r.name, headerSignature: r.header_signature, mapping, accountID: r.account_id }] : []
    })
    .sort((a, b) => a.name.localeCompare(b.name))
}

/** A bank's name as it is saved, and the message for a name already taken. */
export const MAX_BANK_NAME = 80
const cleanName = (name: string) => name.trim().replace(/\s+/g, ' ').slice(0, MAX_BANK_NAME)

function explain(error: unknown, name: string): never {
  if ((error as { code?: string }).code === '23505') {
    throw new UserFacingError(`You already have a bank called "${cleanName(name)}". Choose another name.`)
  }
  throw error
}

export async function createBank(householdID: string, p: Omit<ImportProfile, 'id'>): Promise<string> {
  const name = cleanName(p.name)
  if (!name) throw new UserFacingError('Give this bank a name.')
  const id = crypto.randomUUID()
  await run(supabase.from('import_profiles').insert({
    id, household_id: householdID, name, header_signature: p.headerSignature, mapping: p.mapping, account_id: p.accountID,
  })).catch((e) => explain(e, name))
  return id
}

export async function updateBank(
  householdID: string, id: string, change: Partial<Omit<ImportProfile, 'id'>>,
): Promise<void> {
  const row: Record<string, unknown> = {}
  if (change.name !== undefined) {
    row.name = cleanName(change.name)
    if (!row.name) throw new UserFacingError('Give this bank a name.')
  }
  if (change.mapping !== undefined) row.mapping = change.mapping
  if (change.headerSignature !== undefined) row.header_signature = change.headerSignature
  if (change.accountID !== undefined) row.account_id = change.accountID
  await run(supabase.from('import_profiles').update(row).eq('household_id', householdID).eq('id', id))
    .catch((e) => explain(e, change.name ?? ''))
}

/** Forgets a bank's layout. Lines already imported stay, and are still recognised. */
export async function deleteBank(householdID: string, id: string): Promise<void> {
  await run(supabase.from('import_profiles').delete().eq('household_id', householdID).eq('id', id))
}

/**
 * Inserts the lines. Each batch is one statement, so it is saved completely
 * or not at all. Before each batch the server is asked which of its lines
 * are already saved (an earlier attempt that failed part-way, or another
 * device importing the same file), and those are left out, so pressing
 * Import again after a failure always works. Batches stay small enough for
 * the fingerprints to fit in one request URL.
 */
export const IMPORT_BATCH = 100

export async function saveImport(rows: readonly ImportRow[]): Promise<number> {
  let saved = 0
  for (let i = 0; i < rows.length; i += IMPORT_BATCH) {
    const batch = rows.slice(i, i + IMPORT_BATCH)
    const present = await run(supabase.from('transactions').select('import_fingerprint')
      .eq('household_id', batch[0].household_id).eq('account_id', batch[0].account_id)
      .in('import_fingerprint', batch.map((r) => r.import_fingerprint)))
    const already = new Set((present as { import_fingerprint: string }[]).map((r) => r.import_fingerprint))
    const fresh = batch.filter((r) => !already.has(r.import_fingerprint))
    if (fresh.length) await run(supabase.from('transactions').insert(fresh))
    saved += fresh.length
  }
  return saved
}
