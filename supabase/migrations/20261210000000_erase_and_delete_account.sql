-- Starting over, and leaving for good.
--
-- `erase_household` empties a household's ledger but keeps the household, its
-- members and its protected Uncategorized category. A household with no
-- accounts is one whose setup has not finished, so every phone in it shows
-- first-run setup again. Owners only, and the caller must type the
-- household's name, because this deletes everyone's shared records.
--
-- `delete_owned_households` is called by the `delete-account` Edge Function
-- just before it deletes the user's login with Supabase's admin API. It
-- deletes every household the user created. Households they only joined
-- lose them as a member (the membership row cascades with the login) but
-- keep their data, which belongs to the family that created it.

create function public.erase_household(target_household uuid, confirm_name text)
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

  delete from public.budget_limits where household_id = target_household;
  delete from public.budgets where household_id = target_household;
  delete from public.transactions where household_id = target_household;
  delete from public.recurring_rules where household_id = target_household;
  delete from public.accounts where household_id = target_household;
  delete from public.categories where household_id = target_household and not is_system;
  delete from public.household_invites where household_id = target_household;
end;
$$;

create function public.delete_owned_households(target_user uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  removed integer;
begin
  delete from public.households h
  where exists (
    select 1 from public.household_members m
    where m.household_id = h.id and m.user_id = target_user and m.role = 'owner'
  );
  get diagnostics removed = row_count;
  return removed;
end;
$$;

revoke execute on function public.erase_household(uuid, text) from public, anon;
grant execute on function public.erase_household(uuid, text) to authenticated;

-- Only the Edge Function, holding the service role key, may call this.
revoke execute on function public.delete_owned_households(uuid) from public, anon, authenticated;
grant execute on function public.delete_owned_households(uuid) to service_role;
