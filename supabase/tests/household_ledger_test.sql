-- Row Level Security and integrity tests for the household ledger.
-- Run with `supabase test db` (CI does this on every push).
--
-- Users sign in by setting the same JWT claims Supabase's API would, then
-- switching to the `authenticated` role, so every query below goes through the
-- real policies. Ids created along the way are stashed in transaction-local
-- settings (`test.*`) because the roles change between statements.

begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(24);

insert into auth.users (id, email, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'alex@example.com', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'sam@example.com', 'authenticated', 'authenticated'),
  ('33333333-3333-3333-3333-333333333333', 'jo@example.com', 'authenticated', 'authenticated');

create function pg_temp.sign_in(uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;

create function pg_temp.sign_out() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
  select set_config('role', 'anon', true);
$$;

-- ---------------------------------------------------------------- creating
select pg_temp.sign_in('11111111-1111-1111-1111-111111111111');
select set_config('test.alex_home', public.create_household('Alex family')::text, true);

select is(
  (select role from household_members where household_id = current_setting('test.alex_home')::uuid
     and user_id = '11111111-1111-1111-1111-111111111111'),
  'owner', 'the creator is the owner');
select is(
  (select count(*)::int from categories where household_id = current_setting('test.alex_home')::uuid),
  18, 'a new household gets the 18 starter categories');
select is(
  (select count(*)::int from categories where household_id = current_setting('test.alex_home')::uuid and is_system),
  1, 'exactly one of them is the Uncategorized fallback');
select is(
  (select count(*)::int from accounts where household_id = current_setting('test.alex_home')::uuid),
  1, 'and one Cash account');

select set_config('test.alex_cash',
  (select id::text from accounts where household_id = current_setting('test.alex_home')::uuid), true);
select set_config('test.alex_groceries',
  (select id::text from categories where household_id = current_setting('test.alex_home')::uuid and name = 'Groceries'), true);

select lives_ok(
  $$insert into transactions (id, household_id, amount_minor_units, kind, date, account_id, category_id)
    values ('aaaaaaaa-0000-0000-0000-000000000001', current_setting('test.alex_home')::uuid, 1250, 'expense', now(),
            current_setting('test.alex_cash')::uuid, current_setting('test.alex_groceries')::uuid)$$,
  'a member can add a transaction');

select throws_ok(
  $$insert into households (name) values ('Sneaky')$$,
  '42501', null, 'households cannot be inserted directly, only through create_household');

-- ---------------------------------------------------------------- isolation
select pg_temp.sign_in('22222222-2222-2222-2222-222222222222');

select is((select count(*)::int from households), 0, 'an outsider sees no households');
select is((select count(*)::int from categories), 0, 'an outsider sees no categories');
select is((select count(*)::int from transactions), 0, 'an outsider sees no transactions');

select throws_ok(
  $$insert into transactions (id, household_id, amount_minor_units, kind, date)
    values (gen_random_uuid(), current_setting('test.alex_home')::uuid, 100, 'expense', now())$$,
  '42501', null, 'an outsider cannot write into someone else''s household');

update transactions set amount_minor_units = 1 where id = 'aaaaaaaa-0000-0000-0000-000000000001';
delete from transactions where id = 'aaaaaaaa-0000-0000-0000-000000000001';

select set_config('test.sam_home', public.create_household('Sam family')::text, true);

select throws_ok(
  $$insert into transactions (id, household_id, amount_minor_units, kind, date, account_id)
    values (gen_random_uuid(), current_setting('test.sam_home')::uuid, 100, 'expense', now(),
            current_setting('test.alex_cash')::uuid)$$,
  '23503', null, 'a row cannot point at an account in another household');

select throws_ok(
  $$update categories set household_id = current_setting('test.alex_home')::uuid
    where household_id = current_setting('test.sam_home')::uuid and name = 'Pets'$$,
  '23514', 'Rows cannot move between households', 'a row cannot be moved into another household');

select pg_temp.sign_out();
select throws_ok(
  $$select count(*) from transactions$$,
  '42501', null, 'signed-out visitors cannot read the ledger at all');

reset role;
select is(
  (select amount_minor_units from transactions where id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  1250::bigint, 'the outsider''s update and delete touched nothing');

-- ---------------------------------------------------------------- invites
select pg_temp.sign_in('11111111-1111-1111-1111-111111111111');
insert into household_invites (household_id) values (current_setting('test.alex_home')::uuid);
select set_config('test.code',
  (select code from household_invites where household_id = current_setting('test.alex_home')::uuid), true);

select pg_temp.sign_in('22222222-2222-2222-2222-222222222222');
select is(
  public.accept_household_invite(lower(current_setting('test.code'))),
  current_setting('test.alex_home')::uuid, 'an invite code joins the household (case-insensitive)');
select is(
  (select count(*)::int from transactions where household_id = current_setting('test.alex_home')::uuid),
  1, 'the new member now sees the shared ledger');
select is(
  (select count(*)::int from households), 2, 'and still sees their own household');

select pg_temp.sign_in('33333333-3333-3333-3333-333333333333');
select throws_ok(
  format('select public.accept_household_invite(%L)', current_setting('test.code')),
  'P0002', 'That invite code is not valid', 'an invite works only once');
select throws_ok(
  $$select public.accept_household_invite('NOT-A-CODE')$$,
  'P0002', 'That invite code is not valid', 'an unknown code gets the same message');

-- ---------------------------------------------------------------- integrity
select pg_temp.sign_in('11111111-1111-1111-1111-111111111111');

select throws_ok(
  $$delete from categories where household_id = current_setting('test.alex_home')::uuid and is_system$$,
  '23514', 'The Uncategorized category cannot be deleted', 'the fallback category cannot be deleted');

select throws_ok(
  $$insert into transactions (id, household_id, amount_minor_units, kind, date, occurrence_key)
    values (gen_random_uuid(), current_setting('test.alex_home')::uuid, 500, 'expense', now(), 'rule-1:3'),
           (gen_random_uuid(), current_setting('test.alex_home')::uuid, 500, 'expense', now(), 'rule-1:3')$$,
  '23505', null, 'one recurring occurrence cannot be posted twice');

select throws_ok(
  $$insert into transactions (id, household_id, amount_minor_units, kind, date)
    values (gen_random_uuid(), current_setting('test.alex_home')::uuid, 0, 'expense', now())$$,
  '23514', null, 'a transaction amount must be positive');

delete from accounts where id = current_setting('test.alex_cash')::uuid;
select is(
  (select account_id from transactions where id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  null::uuid, 'deleting an account keeps its transactions and clears the link');
select is(
  (select household_id from transactions where id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  current_setting('test.alex_home')::uuid, 'without clearing the household');

select * from finish();
rollback;
