-- Envelopes: money set aside in each spending category, carried over from
-- month to month.
--
-- An envelope's balance is worked out by the apps, from this table and the
-- ledger, so the website and the phones always agree:
--
--   the latest `start` entry's amount
--   + every `adjust` entry after it
--   - reconciled spending in the category dated after the start's `as_of` day
--   + reconciled refunds (income) in the category dated after that day
--
-- `start` is "what is in this envelope today", typed in by a person. `adjust`
-- adds (positive) or takes out (negative). Moving money between envelopes is
-- two `adjust` entries sharing a `move_id`, saved in one statement.

create table public.envelope_entries (
  id uuid primary key,
  household_id uuid not null references public.households (id) on delete cascade,
  category_id uuid not null,
  kind text not null check (kind in ('start', 'adjust')),
  amount_minor_units bigint not null check (abs(amount_minor_units) <= 99999999999),
  -- The household's calendar day a `start` counts from; spending dated after
  -- it comes out of the envelope. Only on `start` entries.
  as_of date,
  move_id uuid,
  note text check (note is null or length(note) <= 200),
  occurred_at timestamptz not null default now(),
  created_by uuid default auth.uid() references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, id),
  foreign key (household_id, category_id)
    references public.categories (household_id, id) on delete cascade,
  constraint start_has_its_day check ((kind = 'start') = (as_of is not null)),
  constraint only_adjustments_move check (move_id is null or kind = 'adjust'),
  constraint adjustments_are_not_zero check (kind = 'start' or amount_minor_units <> 0)
);

create index envelope_entries_category_idx on public.envelope_entries (household_id, category_id, occurred_at);
create index envelope_entries_move_idx on public.envelope_entries (move_id) where move_id is not null;

create trigger touch_updated_at before update on public.envelope_entries
  for each row execute function private.touch_updated_at();

alter table public.envelope_entries enable row level security;
revoke all on public.envelope_entries from anon;

create policy "members manage rows" on public.envelope_entries for all to authenticated
  using (private.is_household_member(household_id))
  with check (private.is_household_member(household_id));

alter publication powersync add table public.envelope_entries;

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'powersync_role') then
    grant select on public.envelope_entries to powersync_role;
  end if;
end;
$$;

-- Reconciling many lines at once, e.g. after checking a statement.
create index transactions_unreconciled_idx on public.transactions (household_id)
  where not is_reconciled;

-- ---------------------------------------------------------------------------
-- Erase also empties the envelopes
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

  delete from public.envelope_entries where household_id = target_household;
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
