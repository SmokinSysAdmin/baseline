-- One import that adds categories and sets their envelopes' starting amounts.
--
-- Each row names a category and may carry a starting amount:
--   - a name the household doesn't have yet is added as a new category;
--   - a name it already has is not added again;
--   - either way, a row with a starting amount gets a `start` envelope entry
--     dated `starting_day`, which is what the Envelopes page's "Set" does.
-- All or nothing: if any amount cannot be set, no category is added either.

create function public.import_categories_with_envelopes(
  target_household uuid,
  new_rows jsonb,
  starting_day date
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  categories_added integer;
  amounts_set integer;
  next_sort integer;
  problem text;
  deduped jsonb;
begin
  if not exists (select 1 from public.households where id = target_household) then
    raise exception 'Not a member of this household' using errcode = '42501';
  end if;
  if new_rows is null or jsonb_typeof(new_rows) <> 'array' then
    raise exception 'Categories must be a list.' using errcode = '22023';
  end if;
  if jsonb_array_length(new_rows) = 0 then
    raise exception 'There is nothing to import.' using errcode = 'P0001';
  end if;
  if jsonb_array_length(new_rows) > 500 then
    raise exception 'Import at most 500 categories at a time.' using errcode = 'P0001';
  end if;
  if pg_column_size(new_rows) > 1048576 then
    raise exception 'This import is too large. Split it into smaller files.' using errcode = 'P0001';
  end if;
  if starting_day is null then
    raise exception 'Choose the day the starting amounts count from.' using errcode = '22023';
  end if;

  -- The same lock as the other bulk import, so neither misses the other's names.
  perform pg_advisory_xact_lock(hashtextextended('bulk-setup:' || target_household::text, 0));

  select coalesce(max(sort_index) + 1, 0) into next_sort
  from public.categories where household_id = target_household;

  -- The first row for each name wins; later repeats are ignored.
  select jsonb_agg(value order by ord) into deduped
  from (
    select distinct on (lower(trim(r.value->>'name'))) r.value, r.ord
    from jsonb_array_elements(new_rows) with ordinality as r(value, ord)
    order by lower(trim(r.value->>'name')), r.ord
  ) firsts;

  with requested as (
    select r.value, r.ord, lower(trim(r.value->>'name')) as key
    from jsonb_array_elements(deduped) with ordinality as r(value, ord)
  ), fresh as (
    select value, row_number() over (order by ord) as position
    from requested q
    where not exists (
      select 1 from public.categories existing
      where existing.household_id = target_household and lower(trim(existing.name)) = q.key
    )
  ), inserted as (
    insert into public.categories (id, household_id, name, kind, symbol_name, color_hex, is_system, sort_index)
    select gen_random_uuid(), target_household, trim(value->>'name'), value->>'kind',
      value->>'symbol_name', value->>'color_hex', false, next_sort + (position - 1)::integer
    from fresh
    returning 1
  )
  select count(*) into categories_added from inserted;

  -- Every row with an amount must now name exactly one category that can hold money.
  with requested as (
    select r.value, r.ord, lower(trim(r.value->>'name')) as key
    from jsonb_array_elements(deduped) with ordinality as r(value, ord)
  )
  select format('%s %s', trim(q.value->>'name'),
    case
      when count(c.id) > 1 then 'matches more than one category. Rename one of them first.'
      when bool_or(c.kind = 'income') then 'is an income category, so it has no envelope.'
      when bool_or(c.is_system) then 'is the built-in fallback category, so it has no envelope.'
      else 'is archived. Restore it before setting its envelope.'
    end)
  into problem
  from requested q
  join public.categories c
    on c.household_id = target_household and lower(trim(c.name)) = q.key
  where q.value->>'starting_minor_units' is not null
  group by q.key, q.value, q.ord
  having count(c.id) > 1 or bool_or(c.kind = 'income' or c.is_system or c.is_archived)
  order by q.ord
  limit 1;
  if problem is not null then
    raise exception '%', problem using errcode = 'P0001';
  end if;

  with requested as (
    select r.value, lower(trim(r.value->>'name')) as key
    from jsonb_array_elements(deduped) as r(value)
  ), entries as (
    insert into public.envelope_entries (id, household_id, category_id, kind, amount_minor_units, as_of)
    select gen_random_uuid(), target_household, c.id, 'start',
      (q.value->>'starting_minor_units')::bigint, starting_day
    from requested q
    join public.categories c
      on c.household_id = target_household and lower(trim(c.name)) = q.key
    where q.value->>'starting_minor_units' is not null
    returning 1
  )
  select count(*) into amounts_set from entries;

  return jsonb_build_object('categories', categories_added, 'amounts', amounts_set);
end;
$$;

revoke execute on function public.import_categories_with_envelopes(uuid, jsonb, date) from public, anon;
grant execute on function public.import_categories_with_envelopes(uuid, jsonb, date) to authenticated;
