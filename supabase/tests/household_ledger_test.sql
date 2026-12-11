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

select plan(48);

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
select throws_ok(
  $$insert into household_invites (household_id, code) values (current_setting('test.alex_home')::uuid, 'GUESS0000000')$$,
  '42501', null, 'a client cannot choose an invite code');
select set_config('test.code', public.create_invite(current_setting('test.alex_home')::uuid), true);
select is(length(current_setting('test.code')), 12, 'invite codes are 12 characters');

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
select is(
  public.accept_household_invite(current_setting('test.code')),
  null::uuid, 'an invite works only once');
select is(
  public.accept_household_invite('NOT-A-CODE'),
  null::uuid, 'an unknown code gets the same answer');

select throws_ok(
  format('select public.create_invite(%L::uuid)', current_setting('test.alex_home')),
  '42501', 'Only the household owner can invite people', 'only owners can invite');

-- Jo has used 2 wrong codes above; 3 more reach the limit of 5 an hour.
select public.accept_household_invite('WRONG-' || n) from generate_series(1, 3) as n;
select throws_ok(
  $$select public.accept_household_invite('ANOTHER-GUESS')$$,
  'P0001', 'Too many wrong codes. Try again in an hour.', 'wrong codes are throttled');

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

-- ---------------------------------------------------------------- members
select pg_temp.sign_in('22222222-2222-2222-2222-222222222222');
select throws_ok(
  format('select public.remove_member(%L::uuid, %L::uuid)', current_setting('test.alex_home'),
         '11111111-1111-1111-1111-111111111111'),
  '42501', 'Only the household owner can remove people', 'a member cannot remove anyone');
delete from household_members where user_id = '22222222-2222-2222-2222-222222222222';
select is(
  (select count(*)::int from household_members where user_id = '22222222-2222-2222-2222-222222222222'),
  2, 'a direct delete of a membership changes nothing; leaving goes through leave_household');
select throws_ok(
  $$update households set created_by = '22222222-2222-2222-2222-222222222222'$$,
  '23514', 'created_by and created_at cannot be changed', 'who created a household cannot be rewritten');

select pg_temp.sign_in('11111111-1111-1111-1111-111111111111');
select lives_ok(
  format('select public.remove_member(%L::uuid, %L::uuid)', current_setting('test.alex_home'),
         '22222222-2222-2222-2222-222222222222'),
  'the owner can remove a member');
select pg_temp.sign_in('22222222-2222-2222-2222-222222222222');
select is((select count(*)::int from households), 1, 'a removed member loses access at once');

select lives_ok(
  format('select public.leave_household(%L::uuid)', current_setting('test.sam_home')),
  'the last member can leave');
reset role;
select is(
  (select count(*)::int from households where id = current_setting('test.sam_home')::uuid),
  0, 'a household its last member leaves is deleted, ledger and all');

select pg_temp.sign_in('33333333-3333-3333-3333-333333333333');
select public.create_household('One');
select public.create_household('Two');
select public.create_household('Three');
select throws_ok(
  $$select public.create_household('Four')$$,
  'P0001', 'You are already in the maximum number of households', 'one person can be in at most 3 households');

-- ---------------------------------------------------------------- setup
reset role;
delete from household_members where user_id = '33333333-3333-3333-3333-333333333333';
select pg_temp.sign_in('33333333-3333-3333-3333-333333333333');
select set_config('test.blank', public.create_household('Blank slate', false)::text, true);
select is(
  (select count(*)::int from categories where household_id = current_setting('test.blank')::uuid),
  1, 'a household set up in the app starts with only Uncategorized');
select is(
  (select count(*)::int from categories where household_id = current_setting('test.blank')::uuid and is_system),
  1, 'and that one is the protected fallback');
select is(
  (select count(*)::int from accounts where household_id = current_setting('test.blank')::uuid),
  0, 'and no accounts, which is how the app knows setup is unfinished');

-- ---------------------------------------------------------------- erase & delete
select throws_ok(
  format('select public.erase_household(%L::uuid, %L)', current_setting('test.alex_home'), 'Alex family'),
  '42501', 'Only the household owner can erase it', 'only the owner can erase a household');

select pg_temp.sign_in('11111111-1111-1111-1111-111111111111');
select throws_ok(
  format('select public.erase_household(%L::uuid, %L)', current_setting('test.alex_home'), 'Wrong name'),
  'P0001', 'The name typed does not match this household', 'erasing needs the household name typed');
select lives_ok(
  format('select public.erase_household(%L::uuid, %L)', current_setting('test.alex_home'), '  alex FAMILY '),
  'the owner can erase their household, name typed loosely');
select is(
  (select count(*)::int from accounts where household_id = current_setting('test.alex_home')::uuid)
  + (select count(*)::int from transactions where household_id = current_setting('test.alex_home')::uuid),
  0, 'erasing removes every account and entry');
select is(
  (select count(*)::int from categories where household_id = current_setting('test.alex_home')::uuid and is_system),
  1, 'but keeps Uncategorized');
select is(
  (select count(*)::int from households where id = current_setting('test.alex_home')::uuid),
  1, 'and the household itself, so setup can run again');

select throws_ok(
  $$select public.delete_owned_households('11111111-1111-1111-1111-111111111111')$$,
  '42501', null, 'the app cannot call the account-deletion helper directly');
reset role;
set local role service_role;
select is(
  public.delete_owned_households('11111111-1111-1111-1111-111111111111'),
  1, 'deleting an account deletes the households that person created');
reset role;
select is(
  (select count(*)::int from households where id = current_setting('test.alex_home')::uuid),
  0, 'and they are gone');

select * from finish();
rollback;
