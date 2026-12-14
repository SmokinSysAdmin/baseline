-- Hardening after the Phase 2 security review.
--
-- * Invites are created only through `create_invite`, by owners, with a
--   server-generated code. Clients can no longer choose a code, which also
--   closes the "insert a guess and watch for a unique violation" probe.
-- * Wrong invite codes are throttled per user: 5 failures an hour.
-- * Owners can remove members; leaving goes through `leave_household`, which
--   keeps at least one owner and deletes a household its last member leaves.
-- * A user can belong to at most 3 households, so an outsider who signs in
--   cannot create households without limit.
-- * An optional sign-up allow-list, enforced by a Supabase "before user
--   created" auth hook once that hook is switched on in the dashboard.

-- ---------------------------------------------------------------------------
-- Invites: server-generated codes, owners only
-- ---------------------------------------------------------------------------

drop policy "members create invites" on public.household_invites;
drop policy "members revoke invites" on public.household_invites;

create function private.is_household_owner(target uuid)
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
      and m.role = 'owner'
  );
$$;

create policy "owners revoke invites" on public.household_invites
  for delete to authenticated using (private.is_household_owner(household_id));

create function public.create_invite(target_household uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_code text;
begin
  if not private.is_household_owner(target_household) then
    raise exception 'Only the household owner can invite people' using errcode = '42501';
  end if;

  -- 12 characters from 9 random bytes: 48 bits, unguessable in 7 days.
  new_code := upper(substr(encode(extensions.gen_random_bytes(9), 'hex'), 1, 12));

  insert into public.household_invites (household_id, code, created_by)
  values (target_household, new_code, auth.uid());

  return new_code;
end;
$$;

-- ---------------------------------------------------------------------------
-- Accepting invites: throttled, and a wrong code is not an error
-- ---------------------------------------------------------------------------
-- A wrong code returns NULL instead of raising, so the failed attempt this
-- function records is not rolled back with the error.

create table private.invite_attempts (
  user_id uuid not null references auth.users (id) on delete cascade,
  attempted_at timestamptz not null default now()
);

create index invite_attempts_user_idx on private.invite_attempts (user_id, attempted_at);

create or replace function public.accept_household_invite(invite_code text)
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

  if (select count(*) from private.invite_attempts a
      where a.user_id = caller and a.attempted_at > now() - interval '1 hour') >= 5 then
    raise exception 'Too many wrong codes. Try again in an hour.' using errcode = 'P0001';
  end if;

  select * into invite
  from public.household_invites
  where code = upper(trim(invite_code))
  for update;

  if not found or invite.accepted_at is not null or invite.expires_at < now() then
    insert into private.invite_attempts (user_id) values (caller);
    return null;
  end if;

  if (select count(*) from public.household_members m where m.user_id = caller) >= 3 then
    raise exception 'You are already in the maximum number of households' using errcode = 'P0001';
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

-- ---------------------------------------------------------------------------
-- Creating households: capped per user
-- ---------------------------------------------------------------------------

create function private.enforce_membership_cap()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if (select count(*) from public.household_members m where m.user_id = new.user_id) >= 3 then
    raise exception 'You are already in the maximum number of households' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create trigger enforce_membership_cap before insert on public.household_members
  for each row execute function private.enforce_membership_cap();

-- ---------------------------------------------------------------------------
-- Leaving and removing members
-- ---------------------------------------------------------------------------

drop policy "members can leave" on public.household_members;

create function public.leave_household(target_household uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  remaining integer;
begin
  delete from public.household_members
  where household_id = target_household and user_id = caller;
  if not found then
    return;
  end if;

  select count(*) into remaining from public.household_members where household_id = target_household;
  if remaining = 0 then
    -- Nobody can reach it any more; take the ledger with it.
    delete from public.households where id = target_household;
  elsif not exists (
    select 1 from public.household_members where household_id = target_household and role = 'owner'
  ) then
    -- Never leave a household without someone who can manage it.
    update public.household_members set role = 'owner'
    where household_id = target_household
      and user_id = (select user_id from public.household_members
                     where household_id = target_household order by joined_at limit 1);
  end if;
end;
$$;

create function public.remove_member(target_household uuid, member uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_household_owner(target_household) then
    raise exception 'Only the household owner can remove people' using errcode = '42501';
  end if;
  if member = auth.uid() then
    raise exception 'Use leave_household to leave' using errcode = 'P0001';
  end if;
  delete from public.household_members where household_id = target_household and user_id = member;
end;
$$;

-- ---------------------------------------------------------------------------
-- Immutable provenance, and nothing for anon in future tables
-- ---------------------------------------------------------------------------

create function private.protect_household_provenance()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.created_by is distinct from old.created_by or new.created_at <> old.created_at then
    raise exception 'created_by and created_at cannot be changed' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger protect_household_provenance before update on public.households
  for each row execute function private.protect_household_provenance();

alter default privileges in schema public revoke all on tables from anon;

-- ---------------------------------------------------------------------------
-- Optional sign-up allow-list
-- ---------------------------------------------------------------------------
-- While the list is empty anyone may sign up. Once it has rows, only those
-- emails can create an account. Takes effect only after the hook is enabled:
-- Dashboard -> Authentication -> Hooks -> Before User Created ->
-- public.hook_signup_allowlist.

create table private.signup_allowlist (
  email text primary key check (email = lower(email))
);

create function public.hook_signup_allowlist(event jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  candidate text := lower(coalesce(event -> 'user' ->> 'email', ''));
begin
  if not exists (select 1 from private.signup_allowlist)
     or exists (select 1 from private.signup_allowlist where email = candidate) then
    return '{}'::jsonb;
  end if;
  return jsonb_build_object(
    'error', jsonb_build_object('http_code', 403, 'message', 'Baseline is invite-only.')
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.create_invite(uuid) from public, anon;
revoke execute on function public.leave_household(uuid) from public, anon;
revoke execute on function public.remove_member(uuid, uuid) from public, anon;
revoke execute on function public.hook_signup_allowlist(jsonb) from public, anon, authenticated;
grant execute on function public.create_invite(uuid) to authenticated;
grant execute on function public.leave_household(uuid) to authenticated;
grant execute on function public.remove_member(uuid, uuid) to authenticated;
grant execute on function public.hook_signup_allowlist(jsonb) to supabase_auth_admin;
grant usage on schema private to supabase_auth_admin;
grant select on private.signup_allowlist to supabase_auth_admin;
