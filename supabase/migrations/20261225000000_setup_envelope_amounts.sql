-- First-run setup can fill the envelopes too.
--
-- `complete_household_setup` gains `starting_day`. A category in the request
-- may carry `starting_minor_units`: what is in its envelope on that day. It is
-- saved as a `start` envelope entry, in the same transaction as everything
-- else, so setup is still all or nothing. Older clients that send no amounts
-- and no day behave exactly as before.

drop function public.complete_household_setup(uuid, jsonb, jsonb);

create function public.complete_household_setup(
  target_household uuid,
  new_accounts jsonb,
  new_categories jsonb,
  starting_day date default null
)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  problem text;
begin
  -- Row-level security shows a household only to its members.
  if not exists (select 1 from public.households where id = target_household) then
    raise exception 'Not a member of this household' using errcode = '42501';
  end if;
  if jsonb_array_length(coalesce(new_accounts, '[]'::jsonb)) = 0 then
    raise exception 'Add at least one account to start.' using errcode = 'P0001';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('setup:' || target_household::text, 0));
  if exists (select 1 from public.accounts where household_id = target_household) then
    raise exception 'This household is already set up.' using errcode = 'P0001';
  end if;

  select format('%s is an income category, so it has no envelope.', c.name) into problem
  from jsonb_to_recordset(coalesce(new_categories, '[]'::jsonb))
    as c(name text, kind text, starting_minor_units bigint)
  where c.starting_minor_units is not null and c.kind = 'income'
  limit 1;
  if problem is not null then
    raise exception '%', problem using errcode = 'P0001';
  end if;
  if starting_day is null and exists (
    select 1 from jsonb_array_elements(coalesce(new_categories, '[]'::jsonb)) c
    where c->>'starting_minor_units' is not null
  ) then
    raise exception 'Choose the day the starting amounts count from.' using errcode = '22023';
  end if;
  -- A day ahead allows for time zones; later would leave spending uncounted.
  if starting_day > current_date + 1 then
    raise exception 'The starting day can''t be in the future.' using errcode = '22023';
  end if;

  insert into public.categories (id, household_id, name, kind, symbol_name, color_hex, is_system, sort_index)
  select gen_random_uuid(), target_household, c.name, c.kind, c.symbol_name, c.color_hex, false, c.sort_index
  from jsonb_to_recordset(coalesce(new_categories, '[]'::jsonb))
    as c(name text, kind text, symbol_name text, color_hex text, sort_index integer);

  -- The categories were all just added, so each name finds the one it made.
  -- Only the first row for a name counts, as an import would.
  insert into public.envelope_entries (id, household_id, category_id, kind, amount_minor_units, as_of)
  select gen_random_uuid(), target_household, cat.id, 'start', firsts.amount, starting_day
  from (
    select distinct on (lower(trim(c.value->>'name')))
      lower(trim(c.value->>'name')) as key, (c.value->>'starting_minor_units')::bigint as amount
    from jsonb_array_elements(coalesce(new_categories, '[]'::jsonb)) with ordinality as c(value, ord)
    order by lower(trim(c.value->>'name')), c.ord
  ) firsts
  join lateral (
    select id from public.categories
    where household_id = target_household and lower(trim(name)) = firsts.key and not is_system
    order by created_at desc, id
    limit 1
  ) cat on true
  where firsts.amount is not null;

  insert into public.accounts (id, household_id, name, kind, opening_balance_minor_units, currency_code,
    symbol_name, color_hex, sort_index)
  select gen_random_uuid(), target_household, a.value->>'name', a.value->>'kind',
    (a.value->>'opening_balance_minor_units')::bigint, a.value->>'currency_code',
    a.value->>'symbol_name', a.value->>'color_hex', (a.ord - 1)::integer
  from jsonb_array_elements(new_accounts) with ordinality as a(value, ord);
end;
$$;

revoke execute on function public.complete_household_setup(uuid, jsonb, jsonb, date) from public, anon;
grant execute on function public.complete_household_setup(uuid, jsonb, jsonb, date) to authenticated;
