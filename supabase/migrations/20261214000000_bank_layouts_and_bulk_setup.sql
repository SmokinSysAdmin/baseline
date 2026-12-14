-- Named banks, and bulk import of accounts and categories.
--
-- 1. `import_profiles` become the household's own named banks. People choose
--    the bank when they import, so two banks may now share a column layout
--    (two files without headers and the same number of columns used to clash),
--    but two banks may not share a name.
-- 2. `import_accounts_and_categories` adds many accounts and categories in one
--    transaction, skipping names the household already has.

-- ---------------------------------------------------------------------------
-- Banks
-- ---------------------------------------------------------------------------

alter table public.import_profiles
  drop constraint import_profiles_household_id_header_signature_key;

-- Layouts saved before this had names chosen without telling anyone, so two
-- can share one ("Bank file"). The later ones get part of their id added,
-- which no other name can already hold, rather than a number that might.
with numbered as (
  select id, name,
    row_number() over (partition by household_id, lower(trim(name)) order by created_at, id) as n
  from public.import_profiles
)
update public.import_profiles p
set name = left(trim(numbered.name), 66) || ' (' || left(numbered.id::text, 8) || ')'
from numbered
where p.id = numbered.id and numbered.n > 1;

create unique index import_profiles_one_name_per_household
  on public.import_profiles (household_id, lower(trim(name)));

-- Recognising a file looks banks up by their layout.
create index import_profiles_by_signature
  on public.import_profiles (household_id, header_signature);

-- ---------------------------------------------------------------------------
-- Bulk accounts and categories
-- ---------------------------------------------------------------------------

-- Adds the accounts and categories, all or none. A name the household already
-- has (ignoring case and outer spaces), or one repeated in the request, is
-- skipped, so importing the same file twice adds nothing the second time.
-- Returns how many of each were added. Row-level security and the tables'
-- own checks apply, as the function runs as the caller.
create function public.import_accounts_and_categories(
  target_household uuid,
  new_accounts jsonb,
  new_categories jsonb
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  accounts_added integer;
  categories_added integer;
  next_account_sort integer;
  next_category_sort integer;
begin
  if not exists (select 1 from public.households where id = target_household) then
    raise exception 'Not a member of this household' using errcode = '42501';
  end if;
  new_accounts := coalesce(new_accounts, '[]'::jsonb);
  new_categories := coalesce(new_categories, '[]'::jsonb);
  if jsonb_typeof(new_accounts) <> 'array' or jsonb_typeof(new_categories) <> 'array' then
    raise exception 'Accounts and categories must be lists.' using errcode = '22023';
  end if;
  if jsonb_array_length(new_accounts) + jsonb_array_length(new_categories) = 0 then
    raise exception 'There is nothing to import.' using errcode = 'P0001';
  end if;
  -- 500 real rows are well under this; it stops one request carrying huge text.
  if pg_column_size(new_accounts) + pg_column_size(new_categories) > 1048576 then
    raise exception 'This import is too large. Split it into smaller files.' using errcode = 'P0001';
  end if;
  if jsonb_array_length(new_accounts) > 500 or jsonb_array_length(new_categories) > 500 then
    raise exception 'Import at most 500 accounts and 500 categories at a time.' using errcode = 'P0001';
  end if;

  -- Two imports at once into one household would each miss the other's names.
  perform pg_advisory_xact_lock(hashtextextended('bulk-setup:' || target_household::text, 0));

  select coalesce(max(sort_index) + 1, 0) into next_account_sort
  from public.accounts where household_id = target_household;
  select coalesce(max(sort_index) + 1, 0) into next_category_sort
  from public.categories where household_id = target_household;

  with requested as (
    select a.value, a.ord, lower(trim(a.value->>'name')) as key
    from jsonb_array_elements(new_accounts) with ordinality as a(value, ord)
  ), first_of_each as (
    select distinct on (key) value, ord, key from requested order by key, ord
  ), fresh as (
    select value, row_number() over (order by ord) as position
    from first_of_each f
    where not exists (
      select 1 from public.accounts existing
      where existing.household_id = target_household and lower(trim(existing.name)) = f.key
    )
  ), inserted as (
    insert into public.accounts (id, household_id, name, kind, opening_balance_minor_units, currency_code,
      symbol_name, color_hex, sort_index)
    select gen_random_uuid(), target_household, trim(value->>'name'), value->>'kind',
      (value->>'opening_balance_minor_units')::bigint, value->>'currency_code',
      value->>'symbol_name', value->>'color_hex', next_account_sort + (position - 1)::integer
    from fresh
    returning 1
  )
  select count(*) into accounts_added from inserted;

  with requested as (
    select c.value, c.ord, lower(trim(c.value->>'name')) as key
    from jsonb_array_elements(new_categories) with ordinality as c(value, ord)
  ), first_of_each as (
    select distinct on (key) value, ord, key from requested order by key, ord
  ), fresh as (
    select value, row_number() over (order by ord) as position
    from first_of_each f
    where not exists (
      select 1 from public.categories existing
      where existing.household_id = target_household and lower(trim(existing.name)) = f.key
    )
  ), inserted as (
    insert into public.categories (id, household_id, name, kind, symbol_name, color_hex, is_system, sort_index)
    select gen_random_uuid(), target_household, trim(value->>'name'), value->>'kind',
      value->>'symbol_name', value->>'color_hex', false, next_category_sort + (position - 1)::integer
    from fresh
    returning 1
  )
  select count(*) into categories_added from inserted;

  return jsonb_build_object('accounts', accounts_added, 'categories', categories_added);
end;
$$;

revoke execute on function public.import_accounts_and_categories(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.import_accounts_and_categories(uuid, jsonb, jsonb) to authenticated;
