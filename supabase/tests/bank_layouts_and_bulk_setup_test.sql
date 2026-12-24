-- Named banks and the bulk accounts-and-categories import.

begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(16);

insert into auth.users (id, email, aud, role) values
  ('88888888-8888-8888-8888-888888888888', 'lee@example.com', 'authenticated', 'authenticated'),
  ('99999999-9999-9999-9999-999999999999', 'kim@example.com', 'authenticated', 'authenticated');

create function pg_temp.sign_in(uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;

select pg_temp.sign_in('88888888-8888-8888-8888-888888888888');
select set_config('test.home', public.create_household('Lee family', false)::text, true);

create function pg_temp.bank(name text, signature text) returns void language sql as $$
  insert into import_profiles (id, household_id, name, header_signature, mapping)
  values (gen_random_uuid(), current_setting('test.home')::uuid, name, signature, '{"version":1}'::jsonb);
$$;

-- ---------------------------------------------------------------- banks
select lives_ok($$select pg_temp.bank('RCU Chequing', 'columns:7')$$, 'a bank can be saved');
select lives_ok($$select pg_temp.bank('RCU Savings', 'columns:7')$$,
  'two banks may share a column layout');
select throws_ok($$select pg_temp.bank('  rcu chequing ', 'columns:6')$$,
  '23505', null, 'two banks may not share a name, ignoring case and outer spaces');

-- ---------------------------------------------------------------- bulk import
create function pg_temp.account(name text, kind text default 'cash', cents bigint default 0) returns jsonb
language sql as $$
  select jsonb_build_object('name', name, 'kind', kind, 'opening_balance_minor_units', cents,
    'currency_code', 'CAD', 'symbol_name', 'banknote.fill', 'color_hex', '#0F5257');
$$;
create function pg_temp.category(name text, kind text default 'expense') returns jsonb
language sql as $$
  select jsonb_build_object('name', name, 'kind', kind, 'symbol_name', 'tag.fill', 'color_hex', '#0F5257');
$$;

select is(
  import_accounts_and_categories(current_setting('test.home')::uuid,
    jsonb_build_array(pg_temp.account('Chequing', 'cash', 125050), pg_temp.account('Visa', 'card', -4000)),
    jsonb_build_array(pg_temp.category('Groceries'), pg_temp.category('Pay', 'income'))),
  '{"accounts": 2, "categories": 2}'::jsonb,
  'accounts and categories are added together');
select is((select opening_balance_minor_units from accounts where name = 'Chequing'), 125050::bigint,
  'the opening balance is kept');
select is((select kind from categories where name = 'Pay'), 'income', 'the category kind is kept');

select is(
  import_accounts_and_categories(current_setting('test.home')::uuid,
    jsonb_build_array(pg_temp.account(' chequing '), pg_temp.account('Savings'), pg_temp.account('SAVINGS')),
    jsonb_build_array(pg_temp.category('groceries'))),
  '{"accounts": 1, "categories": 0}'::jsonb,
  'names already there, or repeated in the file, are skipped');
select is((select sort_index from accounts where name = 'Savings'), 2,
  'new accounts go after the ones already there');

select throws_ok(
  $$select import_accounts_and_categories(current_setting('test.home')::uuid,
    jsonb_build_array(pg_temp.account('Brokerage'), pg_temp.account('Bad', 'investment')), '[]'::jsonb)$$,
  '23514', null, 'a bad row refuses the whole import');
select is((select count(*) from accounts where name = 'Brokerage'), 0::bigint,
  'and nothing from it is saved');

select throws_ok(
  $$select import_accounts_and_categories(current_setting('test.home')::uuid, '[]'::jsonb, '[]'::jsonb)$$,
  'P0001', 'There is nothing to import.', 'an empty import is refused');
select throws_ok(
  $$select import_accounts_and_categories(current_setting('test.home')::uuid, '{}'::jsonb, '[]'::jsonb)$$,
  '22023', null, 'the lists must be lists');
select throws_ok(
  $$select import_accounts_and_categories(current_setting('test.home')::uuid,
    (select jsonb_agg(pg_temp.account('A' || n)) from generate_series(1, 501) n), '[]'::jsonb)$$,
  'P0001', null, 'at most 500 at a time');

-- ---------------------------------------------------------------- outsiders
select pg_temp.sign_in('99999999-9999-9999-9999-999999999999');
select throws_ok(
  $$select import_accounts_and_categories(current_setting('test.home')::uuid,
    jsonb_build_array(pg_temp.account('Sneaky')), '[]'::jsonb)$$,
  '42501', null, 'someone outside the household cannot import into it');
select is((select count(*) from import_profiles), 0::bigint, 'nor see its banks');

reset role;
select is((select count(*) from accounts where name = 'Sneaky'), 0::bigint, 'and nothing was added');

select * from finish();
rollback;
