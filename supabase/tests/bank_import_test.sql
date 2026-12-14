-- Bank CSV import: transfers, the reconciled flag, import fingerprints and
-- saved bank layouts. Same sign-in approach as household_ledger_test.sql.

begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(22);

insert into auth.users (id, email, aud, role) values
  ('66666666-6666-6666-6666-666666666666', 'pat@example.com', 'authenticated', 'authenticated'),
  ('77777777-7777-7777-7777-777777777777', 'max@example.com', 'authenticated', 'authenticated');

create function pg_temp.sign_in(uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;

select pg_temp.sign_in('66666666-6666-6666-6666-666666666666');
select set_config('test.home', public.create_household('Pat family', false)::text, true);
select set_config('test.chq', gen_random_uuid()::text, true);
select set_config('test.visa', gen_random_uuid()::text, true);
select set_config('test.food', gen_random_uuid()::text, true);

insert into accounts (id, household_id, name, kind, currency_code, symbol_name, color_hex) values
  (current_setting('test.chq')::uuid, current_setting('test.home')::uuid, 'Chequing', 'cash', 'CAD', 'banknote.fill', '#0F5257'),
  (current_setting('test.visa')::uuid, current_setting('test.home')::uuid, 'Visa', 'card', 'CAD', 'creditcard.fill', '#3C6296');
insert into categories (id, household_id, name, kind, symbol_name, color_hex) values
  (current_setting('test.food')::uuid, current_setting('test.home')::uuid, 'Groceries', 'expense', 'cart.fill', '#1F6F78');

create function pg_temp.add(kind text, account text, category uuid, fingerprint text, peer uuid default null)
returns uuid language plpgsql as $$
declare
  new_id uuid := gen_random_uuid();
begin
  insert into transactions (id, household_id, amount_minor_units, kind, date, currency_code,
                            account_id, category_id, import_fingerprint, transfer_peer_id)
  values (new_id, current_setting('test.home')::uuid, 41303, kind, now(), 'CAD',
          current_setting('test.' || account)::uuid, category, fingerprint, peer);
  return new_id;
end;
$$;

-- ---------------------------------------------------------------- reconciled
select set_config('test.manual', pg_temp.add('expense', 'chq', current_setting('test.food')::uuid, null)::text, true);
select ok((select is_reconciled from transactions where id = current_setting('test.manual')::uuid),
  'a row written without the flag (older app builds) counts as reconciled');

-- ---------------------------------------------------------------- transfers
select set_config('test.out', pg_temp.add('transfer_out', 'chq', null, null)::text, true);
select lives_ok(
  format($$select pg_temp.add('transfer_in', 'visa', null, null, %L::uuid)$$, current_setting('test.out')),
  'a transfer can link to its other side');
select throws_ok(
  format($$select pg_temp.add('transfer_out', 'chq', %L::uuid, null)$$, current_setting('test.food')),
  '23514', null, 'a transfer cannot have a category');
select throws_ok(
  format($$select pg_temp.add('expense', 'chq', null, null, %L::uuid)$$, current_setting('test.out')),
  '23514', null, 'only a transfer can link to another row');
select throws_ok(
  $$update transactions set transfer_peer_id = id where id = current_setting('test.out')::uuid$$,
  '23514', null, 'a transfer cannot link to itself');
select throws_ok(
  $$select pg_temp.add('refund', 'chq', null, null)$$,
  '23514', null, 'unknown kinds are still refused');

-- ---------------------------------------------------------------- fingerprints
select set_config('test.fp', repeat('ab', 32), true);
select lives_ok(
  $$select pg_temp.add('expense', 'visa', null, current_setting('test.fp'))$$,
  'an imported line is saved with its fingerprint');
select throws_ok(
  $$select pg_temp.add('expense', 'visa', null, current_setting('test.fp'))$$,
  '23505', null, 'the same line cannot be imported twice into one account');
select lives_ok(
  $$select pg_temp.add('expense', 'chq', null, current_setting('test.fp'))$$,
  'the same fingerprint may appear in another account');
select throws_ok(
  $$select pg_temp.add('expense', 'visa', null, 'not-a-hash')$$,
  '23514', null, 'a fingerprint must be a sha-256 hex digest');
select is(
  (select count(*)::int from transactions where import_fingerprint is null and account_id = current_setting('test.visa')::uuid),
  1, 'manual rows have no fingerprint and never collide');

-- ---------------------------------------------------------------- import profiles
select lives_ok(
  $$insert into import_profiles (id, household_id, name, header_signature, mapping, account_id)
    values (gen_random_uuid(), current_setting('test.home')::uuid, 'Credit union',
            'date|description|amount', '{"date":0,"description":1,"amount":2}', current_setting('test.chq')::uuid)$$,
  'a member saves a bank layout');
select throws_ok(
  $$insert into import_profiles (id, household_id, name, header_signature, mapping)
    values (gen_random_uuid(), current_setting('test.home')::uuid, 'credit UNION', 'other', '{}')$$,
  '23505', null, 'one saved bank per name (from 20261214: banks may share a layout)');
select throws_ok(
  $$insert into import_profiles (id, household_id, name, header_signature, mapping)
    values (gen_random_uuid(), current_setting('test.home')::uuid, 'Array', 'x', '[1,2]')$$,
  '23514', null, 'the mapping must be a JSON object');
select throws_ok(
  format($$insert into import_profiles (id, household_id, name, header_signature, mapping)
    values (gen_random_uuid(), current_setting('test.home')::uuid, 'Huge', 'y', %L::jsonb)$$,
    json_build_object('pad', repeat('x', 5000))::text),
  '23514', null, 'the mapping cannot be huge');

select set_config('test.profile_account', (select account_id::text from import_profiles where name = 'Credit union'), true);
select is(current_setting('test.profile_account'), current_setting('test.chq'), 'the layout remembers its account');

-- ---------------------------------------------------------------- other households
select pg_temp.sign_in('77777777-7777-7777-7777-777777777777');
select is((select count(*)::int from import_profiles), 0, 'outsiders cannot see saved layouts');
select throws_ok(
  $$insert into import_profiles (id, household_id, name, header_signature, mapping)
    values (gen_random_uuid(), current_setting('test.home')::uuid, 'Sneaky', 'z', '{}')$$,
  '42501', null, 'outsiders cannot add saved layouts');
select set_config('test.other', public.create_household('Max family', false)::text, true);
select throws_ok(
  format($$insert into transactions (id, household_id, amount_minor_units, kind, date, transfer_peer_id)
    values (gen_random_uuid(), %L::uuid, 100, 'transfer_in', now(), %L::uuid)$$,
    current_setting('test.other'), current_setting('test.out')),
  '23503', null, 'a transfer cannot link into another household');

-- ---------------------------------------------------------------- erase
select pg_temp.sign_in('66666666-6666-6666-6666-666666666666');
select lives_ok(
  format($$select public.erase_household(%L::uuid, 'Pat family')$$, current_setting('test.home')),
  'erase still works');
select is((select count(*)::int from import_profiles where household_id = current_setting('test.home')::uuid), 0,
  'erase forgets saved layouts');
select is((select count(*)::int from transactions where household_id = current_setting('test.home')::uuid), 0,
  'erase removes linked transfers');

select * from finish();
rollback;
