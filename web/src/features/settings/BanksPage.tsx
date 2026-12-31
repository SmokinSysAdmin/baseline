import { useCallback, useEffect, useState } from 'react'
import { Link } from 'react-router'
import { useHousehold } from '../../app/HouseholdContext'
import { ConfirmDialog } from '../../components/ConfirmDialog'
import { ErrorText, Field } from '../../components/forms'
import { Modal } from '../../components/Modal'
import { EmptyState, PageHeader, Section } from '../../components/ui'
import { deleteBank, loadProfiles, updateBank, type ImportProfile } from '../../data/imports'
import { describeError } from '../../data/mutations'
import { describeLayout } from '../../import/banks'
import { draftFromMapping, mappingFromRoles, type LayoutDraft } from '../../import/columns'
import { CSVError, MAX_FILE_BYTES, readCSV } from '../../import/csv'
import { headerSignature } from '../../import/parse'
import { ColumnMapper } from '../import/ColumnMapper'

/** The household's saved banks: rename, change their columns, or delete them. */
export function BanksPage() {
  const { household, ledger } = useHousehold()
  const [banks, setBanks] = useState<ImportProfile[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [renaming, setRenaming] = useState<ImportProfile | null>(null)
  const [deleting, setDeleting] = useState<ImportProfile | null>(null)
  const [editing, setEditing] = useState<ImportProfile | null>(null)

  const reload = useCallback(async () => {
    try {
      setBanks(await loadProfiles(household.id))
    } catch (e) {
      setError(describeError(e))
    }
  }, [household.id])
  useEffect(() => {
    loadProfiles(household.id).then(setBanks, (e) => setError(describeError(e)))
  }, [household.id])

  const accountName = (id: string | null) => ledger.accounts.find((a) => a.id === id)?.name

  return (
    <>
      <PageHeader title="Banks" actions={<Link to="/settings" className="btn quiet">Back</Link>} />
      <p className="muted">
        Each bank remembers which column of its CSV file holds what, so importing from it needs no setup.
        To add a bank, <Link to="/import">import a file from it</Link> and choose "Add a new bank".
      </p>
      <ErrorText message={error} />
      {banks && banks.length === 0 && (
        <EmptyState title="No banks yet" text="Your first import from a bank saves it here." />
      )}
      {banks && banks.length > 0 && (
        <div className="list card">
          {banks.map((b) => (
            <div key={b.id} className="list-row">
              <div className="grow">
                <div>{b.name}</div>
                <div className="muted small">
                  {describeLayout(b.mapping)}
                  {accountName(b.accountID) && <> · last imported into {accountName(b.accountID)}</>}
                </div>
              </div>
              <div className="row gap">
                <button className="btn quiet small" onClick={() => setRenaming(b)}>Rename</button>
                <button className="btn quiet small" onClick={() => setEditing(b)}>Edit columns</button>
                <button className="btn danger small" onClick={() => setDeleting(b)}>Delete</button>
              </div>
            </div>
          ))}
        </div>
      )}

      {editing && (
        <EditColumns key={editing.id} bank={editing} householdID={household.id}
          currency={ledger.accounts[0]?.currencyCode ?? 'USD'}
          onDone={async () => { setEditing(null); await reload() }} />
      )}
      {renaming && (
        <RenameBank bank={renaming} householdID={household.id}
          onClose={() => setRenaming(null)} onSaved={async () => { setRenaming(null); await reload() }} />
      )}
      {deleting && (
        <DeleteBank bank={deleting} householdID={household.id}
          onClose={() => setDeleting(null)} onDeleted={async () => { setDeleting(null); await reload() }} />
      )}
    </>
  )
}

function RenameBank({ bank, householdID, onClose, onSaved }: {
  bank: ImportProfile; householdID: string; onClose: () => void; onSaved: () => Promise<void>
}) {
  const [name, setName] = useState(bank.name)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  async function save() {
    setBusy(true); setError(null)
    try {
      await updateBank(householdID, bank.id, { name })
      await onSaved()
    } catch (e) {
      setError(describeError(e))
    } finally {
      setBusy(false)
    }
  }
  return (
    <Modal title="Rename bank" onClose={() => { if (!busy) onClose() }} footer={<>
      <button className="btn quiet" onClick={onClose} disabled={busy}>Cancel</button>
      <button className="btn primary" onClick={save} disabled={busy || !name.trim()}>{busy ? 'Saving…' : 'Save'}</button>
    </>}>
      <Field label="Name">
        <input value={name} maxLength={80} autoFocus onChange={(e) => setName(e.target.value)}
          onKeyDown={(e) => { if (e.key === 'Enter' && name.trim()) void save() }} />
      </Field>
      <ErrorText message={error} />
    </Modal>
  )
}

function DeleteBank({ bank, householdID, onClose, onDeleted }: {
  bank: ImportProfile; householdID: string; onClose: () => void; onDeleted: () => Promise<void>
}) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  return (
    <ConfirmDialog
      title={`Delete ${bank.name}?`}
      message="Only the saved columns are deleted. Lines already imported stay, and importing them again is still caught. You can add the bank again with your next file."
      actionLabel="Delete bank" busy={busy} error={error} onClose={onClose}
      onConfirm={async () => {
        setBusy(true); setError(null)
        try {
          await deleteBank(householdID, bank.id)
          await onDeleted()
        } catch (e) {
          setError(describeError(e))
        } finally {
          setBusy(false)
        }
      }} />
  )
}

/** Changing a bank's columns needs one of its files, to show the columns being matched. */
function EditColumns({ bank, householdID, currency, onDone }: {
  bank: ImportProfile; householdID: string; currency: string; onDone: () => Promise<void>
}) {
  const [rows, setRows] = useState<string[][] | null>(null)
  const [draft, setDraft] = useState<LayoutDraft | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const result = draft ? mappingFromRoles(draft.roles, draft.options) : null

  async function choose(file: File | undefined) {
    setError(null); setRows(null); setDraft(null)
    if (!file) return
    if (file.size > MAX_FILE_BYTES) return setError('This file is too large. The limit is 5 MB.')
    try {
      const read = readCSV(await file.text())
      if (read.length === 0) return setError('This file has no lines in it.')
      setRows(read)
      setDraft(draftFromMapping(bank.mapping, read))
    } catch (e) {
      setError(e instanceof CSVError ? e.message : "This file couldn't be read as a CSV file.")
    }
  }

  async function save() {
    if (!rows || !result?.ok) return
    setBusy(true); setError(null)
    try {
      await updateBank(householdID, bank.id, {
        mapping: result.mapping, headerSignature: headerSignature(rows, result.mapping.hasHeader),
      })
      await onDone()
    } catch (e) {
      setError(describeError(e))
    } finally {
      setBusy(false)
    }
  }

  return (
    <Section title={`Columns for ${bank.name}`}>
      <div className="card stack">
        <Field label="Choose a file from this bank" hint="Read on this computer to show its columns. Nothing in it is saved.">
          <input type="file" accept=".csv,text/csv" onChange={(e) => choose(e.target.files?.[0])} />
        </Field>
        {rows && draft && <ColumnMapper rows={rows} draft={draft} currency={currency} onChange={setDraft} />}
        <ErrorText message={error} />
        <div className="row gap">
          <button className="btn primary" onClick={save} disabled={busy || !result?.ok}>{busy ? 'Saving…' : 'Save columns'}</button>
          <button className="btn quiet" onClick={() => void onDone()} disabled={busy}>Cancel</button>
        </div>
      </div>
    </Section>
  )
}
