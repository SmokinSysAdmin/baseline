-- Changes the website makes in one step.
--
-- The phones make each of these changes in one local transaction and upload
-- the result. The website writes straight to the server, so without these
-- functions a dropped connection could leave a change half done: setup with
-- accounts but no categories, a category deleted but its entries not moved.
-- Each function below runs as one transaction.
--
-- They are SECURITY INVOKER: the caller's row-level security applies to
-- every statement, exactly as if the website had sent them one by one. The
-- explicit membership checks only give a clearer error first. (They can't use
-- private.is_household_member: callers have no access to that schema.)
--
-- Also: one limit per category per budget, which the app has always assumed
-- (BudgetDraftValidator refuses duplicates) but the database never enforced.

-- ------------------------------------------------------------ budget limits

-- Any duplicates that already exist keep the oldest row.
delete from public.budget_limits a
using public.budget_limits b
where a.budget_id = b.budget_id
  and a.category_id = b.category_id
  and (a.created_at, a.id) > (b.created_at, b.id);

alter table public.budget_limits
  add constraint budget_limits_one_per_category unique (budget_id, category_id);

-- ------------------------------------------------------------ setup

-- First-run setup: the chosen categories, then the accounts, all or nothing.
-- An account is what marks setup finished, so a household that already has
-- one is refused; the advisory lock stops two devices finishing it at once.
create function public.complete_household_setup(
  target_household uuid,
  new_accounts jsonb,
  new_categories jsonb
)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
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

  insert into public.categories (id, household_id, name, kind, symbol_name, color_hex, is_system, sort_index)
  select gen_random_uuid(), target_household, c.name, c.kind, c.symbol_name, c.color_hex, false, c.sort_index
  from jsonb_to_recordset(coalesce(new_categories, '[]'::jsonb))
    as c(name text, kind text, symbol_name text, color_hex text, sort_index integer);

  insert into public.accounts (id, household_id, name, kind, opening_balance_minor_units, currency_code,
    symbol_name, color_hex, sort_index)
  select gen_random_uuid(), target_household, a.name, a.kind, a.opening_balance_minor_units, a.currency_code,
    a.symbol_name, a.color_hex, (a.ord - 1)::integer
  from jsonb_to_recordset(new_accounts) with ordinality
    as a(name text, kind text, opening_balance_minor_units bigint, currency_code text, symbol_name text,
         color_hex text, ord bigint);
end;
$$;

-- ------------------------------------------------------------ accounts

-- Deletes an account, first moving its entries and recurring items to
-- `destination` (entries take its currency), or, with no destination,
-- deleting its entries and leaving its recurring items without an account.
create function public.delete_account_moving(target_account uuid, destination uuid)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  home uuid;
  destination_currency text;
begin
  select household_id into home from public.accounts where id = target_account;
  if home is null then
    raise exception 'This account was already deleted.' using errcode = 'P0001';
  end if;

  if destination is not null then
    if destination = target_account then
      raise exception 'Choose a different account to move these transactions to.' using errcode = 'P0001';
    end if;
    select currency_code into destination_currency
    from public.accounts where id = destination and household_id = home;
    if destination_currency is null then
      raise exception 'The account to move them to was deleted.' using errcode = 'P0001';
    end if;
    update public.transactions set account_id = destination, currency_code = destination_currency
    where account_id = target_account and household_id = home;
    update public.recurring_rules set account_id = destination
    where account_id = target_account and household_id = home;
  else
    delete from public.transactions where account_id = target_account and household_id = home;
  end if;

  delete from public.accounts where id = target_account and household_id = home;
end;
$$;

-- ------------------------------------------------------------ categories

-- Deletes a category, moving its entries and recurring items to
-- `destination`, or to the household's Uncategorized when null. Its budget
-- limits go with it. Uncategorized itself is protected by a trigger.
create function public.delete_category_moving(target_category uuid, destination uuid)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  home uuid;
  target uuid := destination;
begin
  select household_id into home from public.categories where id = target_category;
  if home is null then
    raise exception 'This category was already deleted.' using errcode = 'P0001';
  end if;
  if target = target_category then
    raise exception 'Choose a different category to move these transactions to.' using errcode = 'P0001';
  end if;

  if target is null then
    select id into target from public.categories
    where household_id = home and is_system
    order by sort_index limit 1;
  elsif not exists (select 1 from public.categories where id = target and household_id = home) then
    raise exception 'The category to move them to was deleted.' using errcode = 'P0001';
  end if;

  update public.transactions set category_id = target where category_id = target_category and household_id = home;
  update public.recurring_rules set category_id = target where category_id = target_category and household_id = home;
  delete from public.budget_limits where category_id = target_category and household_id = home;
  delete from public.categories where id = target_category and household_id = home;
end;
$$;

-- ------------------------------------------------------------ budgets

-- Creates or updates a budget and makes its limits exactly `new_limits`
-- (an array of {category_id, limit_minor_units}), keeping the ids of limits
-- that stay so the phones see an update rather than a delete and insert.
create function public.save_budget(
  target_household uuid,
  target_budget uuid,
  budget_name text,
  first_year integer,
  first_month integer,
  last_year integer,
  last_month integer,
  repeats boolean,
  total_limit bigint,
  colour text,
  new_limits jsonb
)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  -- Row-level security shows a household only to its members.
  if not exists (select 1 from public.households where id = target_household) then
    raise exception 'Not a member of this household' using errcode = '42501';
  end if;
  if jsonb_array_length(coalesce(new_limits, '[]'::jsonb)) = 0 then
    raise exception 'Add at least one category limit.' using errcode = 'P0001';
  end if;

  insert into public.budgets (id, household_id, name, start_year, start_month, end_year, end_month,
    repeats_monthly, total_limit_minor_units, color_hex)
  values (target_budget, target_household, budget_name, first_year, first_month, last_year, last_month,
    repeats, total_limit, colour)
  on conflict (id) do update set
    name = excluded.name, start_year = excluded.start_year, start_month = excluded.start_month,
    end_year = excluded.end_year, end_month = excluded.end_month, repeats_monthly = excluded.repeats_monthly,
    total_limit_minor_units = excluded.total_limit_minor_units, color_hex = excluded.color_hex
  where public.budgets.household_id = target_household;

  if not found then
    raise exception 'This budget belongs to another household' using errcode = '42501';
  end if;

  delete from public.budget_limits l
  where l.budget_id = target_budget and l.household_id = target_household
    and (l.category_id is null or l.category_id not in (
      select (x->>'category_id')::uuid from jsonb_array_elements(new_limits) x));

  insert into public.budget_limits (id, household_id, budget_id, category_id, limit_minor_units, sort_index)
  select gen_random_uuid(), target_household, target_budget, n.category_id, n.limit_minor_units, (n.ord - 1)::integer
  from jsonb_to_recordset(new_limits) with ordinality as n(category_id uuid, limit_minor_units bigint, ord bigint)
  on conflict (budget_id, category_id) do update set
    limit_minor_units = excluded.limit_minor_units, sort_index = excluded.sort_index;
end;
$$;

revoke execute on function public.complete_household_setup(uuid, jsonb, jsonb) from public, anon;
revoke execute on function public.delete_account_moving(uuid, uuid) from public, anon;
revoke execute on function public.delete_category_moving(uuid, uuid) from public, anon;
revoke execute on function public.save_budget(uuid, uuid, text, integer, integer, integer, integer, boolean, bigint, text, jsonb) from public, anon;
grant execute on function public.complete_household_setup(uuid, jsonb, jsonb) to authenticated;
grant execute on function public.delete_account_moving(uuid, uuid) to authenticated;
grant execute on function public.delete_category_moving(uuid, uuid) to authenticated;
grant execute on function public.save_budget(uuid, uuid, text, integer, integer, integer, integer, boolean, bigint, text, jsonb) to authenticated;
