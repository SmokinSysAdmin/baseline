import type { PostgrestError } from '@supabase/supabase-js'
import { supabase } from '../lib/supabase'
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

/** Saved layouts. One whose mapping no longer reads is skipped rather than trusted. */
export async function loadProfiles(householdID: string): Promise<ImportProfile[]> {
  const rows = await run(supabase.from('import_profiles')
    .select('id,name,header_signature,mapping,account_id').eq('household_id', householdID))
  return (rows as ProfileRow[]).flatMap((r) => {
    const mapping = decodeMapping(r.mapping)
    return mapping ? [{ id: r.id, name: r.name, headerSignature: r.header_signature, mapping, accountID: r.account_id }] : []
  })
}

/** Remembers how to read this bank's file and which account it went into. */
export async function saveProfile(householdID: string, p: Omit<ImportProfile, 'id'> & { id?: string }): Promise<void> {
  await run(supabase.from('import_profiles').upsert({
    id: p.id ?? crypto.randomUUID(), household_id: householdID, name: p.name.trim().slice(0, 80) || 'Bank file',
    header_signature: p.headerSignature, mapping: p.mapping, account_id: p.accountID,
  }, { onConflict: 'household_id,header_signature' }))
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
