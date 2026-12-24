-- Stage 3, step A: importing bank CSV files.
--
-- Four changes to transactions, one new table:
--
-- 1. Transfers. Money moving between the household's own accounts (a Visa
--    payment from chequing, an e-Transfer to savings) is neither spending nor
--    income. Two new kinds carry the direction for the account balance:
--    `transfer_out` lowers it, `transfer_in` raises it. A transfer never has a
--    category, so it never touches a budget or an envelope.
--    `transfer_peer_id` optionally links the two sides once both are recorded.
-- 2. `is_reconciled`. Envelopes only move for reconciled lines. The default is
--    TRUE so everything already in the ledger, and every manual entry from an
--    app build that predates this column, counts as reconciled (owner
--    decision: what you type yourself is confirmed). Imports write FALSE.
-- 3. `import_fingerprint`. Identifies one line of one bank file, so importing
--    the same or an overlapping file again skips what is already there. The
--    website and the app compute it identically; the unique index below is the
--    backstop when two devices import the same file.
-- 4. `import_profiles`. How to read a bank's file (which column is which), saved
--    per household so the second file from the same bank needs no setup.

-- ---------------------------------------------------------------------------
-- Transactions
-- ---------------------------------------------------------------------------

alter table public.transactions drop constraint transactions_kind_check;
alter table public.transactions add constraint transactions_kind_check
  check (kind in ('expense', 'income', 'transfer_in', 'transfer_out'));

alter table public.transactions
  add column is_reconciled boolean not null default true,
  add column import_fingerprint text
    check (import_fingerprint is null or import_fingerprint ~ '^[0-9a-f]{64}$'),
  add column transfer_peer_id uuid;

-- Needed so a transfer can only point at a row in its own household.
alter table public.transactions
  add constraint transactions_household_id_id_key unique (household_id, id);

alter table public.transactions
  add constraint transactions_transfer_peer_fkey
    foreign key (household_id, transfer_peer_id)
    references public.transactions (household_id, id)
    on delete set null (transfer_peer_id),
  add constraint transactions_transfer_has_no_category
    check (kind not in ('transfer_in', 'transfer_out') or category_id is null),
  add constraint transactions_peer_only_on_transfers
    check (transfer_peer_id is null or kind in ('transfer_in', 'transfer_out')),
  add constraint transactions_peer_is_not_self
    check (transfer_peer_id is distinct from id);

create unique index transactions_one_per_import_line
  on public.transactions (household_id, account_id, import_fingerprint)
  where import_fingerprint is not null;

create index transactions_transfer_peer_id_idx
  on public.transactions (transfer_peer_id) where transfer_peer_id is not null;

-- ---------------------------------------------------------------------------
-- Saved bank file layouts
-- ---------------------------------------------------------------------------

create table public.import_profiles (
  id uuid primary key,
  household_id uuid not null references public.households (id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  -- What identifies this bank's file: its header row, normalised, or for a
  -- file without headers its column count. Computed by the apps.
  header_signature text not null check (length(header_signature) between 1 and 2000),
  -- Which column holds what, and how to read dates and amounts. Read by the
  -- apps; the database only checks it is a small JSON object.
  mapping jsonb not null
    check (jsonb_typeof(mapping) = 'object' and pg_column_size(mapping) <= 4096),
  -- The account this bank's file was last imported into, offered next time.
  account_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, id),
  unique (household_id, header_signature),
  foreign key (household_id, account_id)
    references public.accounts (household_id, id) on delete set null (account_id)
);

create index import_profiles_account_id_idx on public.import_profiles (account_id);

create trigger touch_updated_at before update on public.import_profiles
  for each row execute function private.touch_updated_at();

alter table public.import_profiles enable row level security;
revoke all on public.import_profiles from anon;

create policy "members manage rows" on public.import_profiles for all to authenticated
  using (private.is_household_member(household_id))
  with check (private.is_household_member(household_id));

alter publication powersync add table public.import_profiles;

-- The PowerSync replication role is created by hand in the dashboard (it has a
-- password), so it only exists in production. Grant it the new table there.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'powersync_role') then
    grant select on public.import_profiles to powersync_role;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Erase also forgets saved bank layouts
-- ---------------------------------------------------------------------------

create or replace function public.erase_household(target_household uuid, confirm_name text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actual_name text;
begin
  if not private.is_household_owner(target_household) then
    raise exception 'Only the household owner can erase it' using errcode = '42501';
  end if;

  select name into actual_name from public.households where id = target_household;
  if lower(trim(confirm_name)) is distinct from lower(trim(actual_name)) then
    raise exception 'The name typed does not match this household' using errcode = 'P0001';
  end if;

  delete from public.import_profiles where household_id = target_household;
  delete from public.budget_limits where household_id = target_household;
  delete from public.budgets where household_id = target_household;
  delete from public.transactions where household_id = target_household;
  delete from public.recurring_rules where household_id = target_household;
  delete from public.accounts where household_id = target_household;
  delete from public.categories where household_id = target_household and not is_system;
  delete from public.household_invites where household_id = target_household;
end;
$$;
