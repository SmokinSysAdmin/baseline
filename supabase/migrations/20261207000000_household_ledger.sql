-- Baseline: the shared household ledger.
--
-- Every ledger row belongs to exactly one household, and a signed-in user can
-- read and write a household's rows only while they are a member of it. Row
-- Level Security enforces that here, in the database, so the iOS app, the web
-- app and anything else holding a user's token get the same answer.
--
-- Ids are UUIDs generated on the device, because rows are created offline and
-- uploaded later by PowerSync. Column names mirror the app's SwiftData records
-- (`amountMinorUnits` -> `amount_minor_units`) so the mapping stays mechanical.

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- Outside `public`, so the Data API never exposes them as RPC endpoints.
create schema if not exists private;

create function private.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Households and membership
-- ---------------------------------------------------------------------------

create table public.households (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 80),
  -- Nullable so deleting the creator's login does not take the family's ledger with it.
  created_by uuid default auth.uid() references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.household_members (
  household_id uuid not null references public.households (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'member')),
  joined_at timestamptz not null default now(),
  primary key (household_id, user_id)
);

create index household_members_user_id_idx on public.household_members (user_id);

create table public.household_invites (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households (id) on delete cascade,
  -- Typed by a family member on their own device. 12 hex characters (48
  -- random bits) so a code cannot be guessed within its 7-day life.
  code text not null unique default upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12)),
  created_by uuid not null default auth.uid() references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days',
  accepted_by uuid references auth.users (id) on delete set null,
  accepted_at timestamptz
);

create index household_invites_household_id_idx on public.household_invites (household_id);

-- Security definer so the RLS policies below can ask "is this user a member?"
-- without the membership table's own policy recursing into itself.
create function private.is_household_member(target uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.household_members m
    where m.household_id = target
      and m.user_id = (select auth.uid())
  );
$$;

-- ---------------------------------------------------------------------------
-- Ledger tables
-- ---------------------------------------------------------------------------
-- Each one carries `household_id`, plus a `(household_id, id)` unique key so
-- that references between ledger rows can be composite foreign keys: a
-- transaction can only point at an account in its own household.

create table public.accounts (
  id uuid primary key,
  household_id uuid not null references public.households (id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  kind text not null check (kind in ('cash', 'card')),
  -- May be negative: a card can start life already owing money.
  opening_balance_minor_units bigint not null default 0,
  currency_code text not null default 'USD' check (currency_code ~ '^[A-Z]{3}$'),
  symbol_name text not null,
  color_hex text not null check (color_hex ~ '^#[0-9A-Fa-f]{6}$'),
  sort_index integer not null default 0,
  is_archived boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, id)
);

create table public.categories (
  id uuid primary key,
  household_id uuid not null references public.households (id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  symbol_name text not null,
  color_hex text not null check (color_hex ~ '^#[0-9A-Fa-f]{6}$'),
  kind text not null check (kind in ('expense', 'income', 'both')),
  -- The "Uncategorized" fallback. Category deletion reassigns entries to it,
  -- so every household has exactly one and it can never be removed.
  is_system boolean not null default false,
  sort_index integer not null default 0,
  is_archived boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, id)
);

create unique index categories_one_system_per_household
  on public.categories (household_id) where is_system;

create table public.recurring_rules (
  id uuid primary key,
  household_id uuid not null references public.households (id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  amount_minor_units bigint not null check (amount_minor_units > 0),
  kind text not null check (kind in ('expense', 'income')),
  cadence text not null check (cadence in ('weekly', 'biweekly', 'monthly', 'yearly')),
  anchor_date timestamptz not null,
  occurrence_index integer not null default 0 check (occurrence_index >= 0),
  next_due_date timestamptz not null,
  end_date timestamptz,
  is_active boolean not null default true,
  auto_post boolean not null default false,
  note text not null default '',
  account_id uuid,
  category_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, id),
  foreign key (household_id, account_id)
    references public.accounts (household_id, id) on delete set null (account_id),
  foreign key (household_id, category_id)
    references public.categories (household_id, id) on delete set null (category_id)
);

create table public.transactions (
  id uuid primary key,
  household_id uuid not null references public.households (id) on delete cascade,
  amount_minor_units bigint not null check (amount_minor_units > 0),
  kind text not null check (kind in ('expense', 'income')),
  date timestamptz not null,
  note text not null default '',
  payee text not null default '',
  currency_code text not null default 'USD' check (currency_code ~ '^[A-Z]{3}$'),
  origin_rule_id uuid,
  -- Identifies one occurrence of a recurring rule. Empty for manual entries.
  occurrence_key text not null default '',
  account_id uuid,
  category_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (household_id, account_id)
    references public.accounts (household_id, id) on delete set null (account_id),
  foreign key (household_id, category_id)
    references public.categories (household_id, id) on delete set null (category_id),
  foreign key (household_id, origin_rule_id)
    references public.recurring_rules (household_id, id) on delete set null (origin_rule_id)
);

-- Two family phones can both be offline when a recurring bill falls due, and
-- both will post it. The app derives the transaction id from the rule and the
-- occurrence so the two uploads are the same row; this index is the backstop.
create unique index transactions_one_per_occurrence
  on public.transactions (household_id, occurrence_key) where occurrence_key <> '';

create index transactions_household_date_idx on public.transactions (household_id, date desc);
create index transactions_account_id_idx on public.transactions (account_id);
create index transactions_category_id_idx on public.transactions (category_id);

create table public.budgets (
  id uuid primary key,
  household_id uuid not null references public.households (id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  start_year integer not null check (start_year between 2000 and 2200),
  start_month integer not null check (start_month between 1 and 12),
  end_year integer check (end_year between 2000 and 2200),
  end_month integer check (end_month between 1 and 12),
  repeats_monthly boolean not null default true,
  total_limit_minor_units bigint check (total_limit_minor_units >= 0),
  color_hex text not null check (color_hex ~ '^#[0-9A-Fa-f]{6}$'),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, id),
  check ((end_year is null) = (end_month is null))
);

create table public.budget_limits (
  id uuid primary key,
  household_id uuid not null references public.households (id) on delete cascade,
  budget_id uuid not null,
  category_id uuid,
  limit_minor_units bigint not null check (limit_minor_units >= 0),
  sort_index integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (household_id, budget_id)
    references public.budgets (household_id, id) on delete cascade,
  foreign key (household_id, category_id)
    references public.categories (household_id, id) on delete set null (category_id)
);

create index budget_limits_budget_id_idx on public.budget_limits (budget_id);

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------

create trigger touch_updated_at before update on public.households
  for each row execute function private.touch_updated_at();
create trigger touch_updated_at before update on public.accounts
  for each row execute function private.touch_updated_at();
create trigger touch_updated_at before update on public.categories
  for each row execute function private.touch_updated_at();
create trigger touch_updated_at before update on public.recurring_rules
  for each row execute function private.touch_updated_at();
create trigger touch_updated_at before update on public.transactions
  for each row execute function private.touch_updated_at();
create trigger touch_updated_at before update on public.budgets
  for each row execute function private.touch_updated_at();
create trigger touch_updated_at before update on public.budget_limits
  for each row execute function private.touch_updated_at();

-- The fallback category is fixed once created: not deletable, not demotable,
-- and no other category can be promoted to it.
create function private.protect_system_category()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    -- Allowed only when the whole household is being deleted (cascade).
    if old.is_system and exists (select 1 from public.households h where h.id = old.household_id) then
      raise exception 'The Uncategorized category cannot be deleted'
        using errcode = 'check_violation';
    end if;
    return old;
  end if;
  if old.is_system <> new.is_system then
    raise exception 'is_system cannot be changed'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger protect_system_category before update or delete on public.categories
  for each row execute function private.protect_system_category();

create function private.forbid_household_move()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.household_id <> old.household_id then
    raise exception 'Rows cannot move between households'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger forbid_household_move before update on public.accounts
  for each row execute function private.forbid_household_move();
create trigger forbid_household_move before update on public.categories
  for each row execute function private.forbid_household_move();
create trigger forbid_household_move before update on public.recurring_rules
  for each row execute function private.forbid_household_move();
create trigger forbid_household_move before update on public.transactions
  for each row execute function private.forbid_household_move();
create trigger forbid_household_move before update on public.budgets
  for each row execute function private.forbid_household_move();
create trigger forbid_household_move before update on public.budget_limits
  for each row execute function private.forbid_household_move();

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------

alter table public.households enable row level security;
alter table public.household_members enable row level security;
alter table public.household_invites enable row level security;
alter table public.accounts enable row level security;
alter table public.categories enable row level security;
alter table public.recurring_rules enable row level security;
alter table public.transactions enable row level security;
alter table public.budgets enable row level security;
alter table public.budget_limits enable row level security;

-- Nothing here is for signed-out visitors.
revoke all on all tables in schema public from anon;

-- Households are created and joined only through the functions below, which
-- also write the membership row; there is no direct insert policy.
create policy "members read their household" on public.households
  for select to authenticated using (private.is_household_member(id));
create policy "members rename their household" on public.households
  for update to authenticated
  using (private.is_household_member(id))
  with check (private.is_household_member(id));

create policy "members see who is in their household" on public.household_members
  for select to authenticated using (private.is_household_member(household_id));
create policy "members can leave" on public.household_members
  for delete to authenticated using (user_id = (select auth.uid()));

create policy "members read invites" on public.household_invites
  for select to authenticated using (private.is_household_member(household_id));
create policy "members create invites" on public.household_invites
  for insert to authenticated
  with check (
    private.is_household_member(household_id)
    and created_by = (select auth.uid())
    and accepted_by is null
    and accepted_at is null
  );
create policy "members revoke invites" on public.household_invites
  for delete to authenticated using (private.is_household_member(household_id));

-- The six ledger tables share one rule: full access while a member.
do $$
declare
  t text;
begin
  foreach t in array array['accounts', 'categories', 'recurring_rules', 'transactions', 'budgets', 'budget_limits']
  loop
    execute format(
      'create policy "members manage rows" on public.%I for all to authenticated
         using (private.is_household_member(household_id))
         with check (private.is_household_member(household_id))',
      t
    );
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Functions the apps call
-- ---------------------------------------------------------------------------

-- Creates a household with the caller as owner and seeds the same starter
-- categories and account the app ships with, so a new household looks like a
-- fresh install. Seeding here, once, rather than on each device, is what stops
-- two phones each creating their own "Groceries".
create function public.create_household(household_name text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  new_id uuid;
begin
  if caller is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;

  insert into public.households (name, created_by)
  values (household_name, caller)
  returning id into new_id;

  insert into public.household_members (household_id, user_id, role)
  values (new_id, caller, 'owner');

  insert into public.categories (id, household_id, name, symbol_name, color_hex, kind, is_system, sort_index)
  select gen_random_uuid(), new_id, c.name, c.symbol, c.color, c.kind, c.is_system, c.sort_index
  from (values
    ('Groceries', 'cart.fill', '#1F6F78', 'expense', false, 0),
    ('Eating Out', 'fork.knife', '#2A8B7A', 'expense', false, 1),
    ('Coffee & Snacks', 'cup.and.saucer.fill', '#C08A2E', 'expense', false, 2),
    ('Getting Around', 'bus', '#3C6296', 'expense', false, 3),
    ('Fuel & Parking', 'fuelpump.fill', '#7A4A86', 'expense', false, 4),
    ('Rent & Home', 'house.fill', '#2E7391', 'expense', false, 5),
    ('Power & Water', 'lightbulb.fill', '#A08A33', 'expense', false, 6),
    ('Phone & Internet', 'wifi', '#56508F', 'expense', false, 7),
    ('Health & Pharmacy', 'cross.case.fill', '#B14A55', 'expense', false, 8),
    ('Sport & Fitness', 'figure.walk', '#3E8F4E', 'expense', false, 9),
    ('Going Out', 'film.fill', '#9C4470', 'expense', false, 10),
    ('Clothes', 'tshirt.fill', '#C4722F', 'expense', false, 11),
    ('Pets', 'pawprint.fill', '#6E9440', 'expense', false, 12),
    ('Subscriptions', 'doc.text.fill', '#BB5A3C', 'expense', false, 13),
    ('Pay', 'briefcase.fill', '#2F7D5B', 'income', false, 20),
    ('Side Work', 'dollarsign.circle.fill', '#157F86', 'income', false, 21),
    ('Gifts & Refunds', 'gift.fill', '#D1A03A', 'income', false, 22),
    ('Uncategorized', 'tag.fill', '#5C6B6E', 'both', true, 900)
  ) as c(name, symbol, color, kind, is_system, sort_index);

  insert into public.accounts (id, household_id, name, kind, currency_code, symbol_name, color_hex)
  values (gen_random_uuid(), new_id, 'Cash', 'cash', 'USD', 'banknote.fill', '#0F5257');

  return new_id;
end;
$$;

-- Joins the household an invite belongs to. Codes are single-use and expire.
create function public.accept_household_invite(invite_code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  invite public.household_invites%rowtype;
begin
  if caller is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;

  select * into invite
  from public.household_invites
  where code = upper(trim(invite_code))
  for update;

  if not found or invite.accepted_at is not null or invite.expires_at < now() then
    -- One message for all three, so a guesser learns nothing about which
    -- codes exist.
    raise exception 'That invite code is not valid' using errcode = 'P0002';
  end if;

  insert into public.household_members (household_id, user_id, role)
  values (invite.household_id, caller, 'member')
  on conflict do nothing;

  update public.household_invites
  set accepted_by = caller, accepted_at = now()
  where id = invite.id;

  return invite.household_id;
end;
$$;

revoke execute on function public.create_household(text) from public, anon;
revoke execute on function public.accept_household_invite(text) from public, anon;
grant execute on function public.create_household(text) to authenticated;
grant execute on function public.accept_household_invite(text) to authenticated;

-- ---------------------------------------------------------------------------
-- PowerSync
-- ---------------------------------------------------------------------------
-- PowerSync reads changes through logical replication of this publication.
-- The replication role itself carries a password, so it is created by hand in
-- the dashboard, not here.
create publication powersync for table
  public.household_members,
  public.households,
  public.accounts,
  public.categories,
  public.recurring_rules,
  public.transactions,
  public.budgets,
  public.budget_limits;
