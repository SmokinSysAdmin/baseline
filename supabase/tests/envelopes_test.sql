-- Envelope entries: the rules the apps' envelope balances rely on.

begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(11);

insert into auth.users (id, email, aud, role) values
  ('aaaaaaaa-0000-0000-0000-00000000000a', 'ana@example.com', 'authenticated', 'authenticated'),
  ('bbbbbbbb-0000-0000-0000-00000000000b', 'bo@example.com', 'authenticated', 'authenticated');

create function pg_temp.sign_in(uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;

select pg_temp.sign_in('aaaaaaaa-0000-0000-0000-00000000000a');
select set_config('test.home', public.create_household('Ana family', false)::text, true);
select set_config('test.food', gen_random_uuid()::text, true);
select set_config('test.fun', gen_random_uuid()::text, true);
insert into categories (id, household_id, name, kind, symbol_name, color_hex) values
  (current_setting('test.food')::uuid, current_setting('test.home')::uuid, 'Groceries', 'expense', 'cart.fill', '#1F6F78'),
  (current_setting('test.fun')::uuid, current_setting('test.home')::uuid, 'Fun', 'expense', 'film.fill', '#9C4470');

create function pg_temp.entry(kind text, category text, cents bigint, as_of date default null, move uuid default null)
returns void language sql as $$
  insert into envelope_entries (id, household_id, category_id, kind, amount_minor_units, as_of, move_id)
  values (gen_random_uuid(), current_setting('test.home')::uuid, current_setting('test.' || category)::uuid,
          kind, cents, as_of, move);
$$;

select lives_ok($$select pg_temp.entry('start', 'food', 45000, '2026-12-15')$$, 'a starting amount is saved');
select is((select created_by from envelope_entries limit 1), 'aaaaaaaa-0000-0000-0000-00000000000a'::uuid,
  'it records who set it');
select lives_ok($$select pg_temp.entry('start', 'fun', -2500, '2026-12-15')$$, 'an envelope may start overspent');
select throws_ok($$select pg_temp.entry('start', 'food', 100)$$, '23514', null, 'a start needs its day');
select throws_ok($$select pg_temp.entry('adjust', 'food', 100, '2026-12-15')$$, '23514', null,
  'only a start has a day');
select throws_ok($$select pg_temp.entry('adjust', 'food', 0)$$, '23514', null, 'an adjustment of nothing is refused');
select throws_ok($$select pg_temp.entry('start', 'food', 100, '2026-12-15', gen_random_uuid())$$, '23514', null,
  'only adjustments can be part of a move');

select set_config('test.move', gen_random_uuid()::text, true);
select lives_ok(format($$
  insert into envelope_entries (id, household_id, category_id, kind, amount_minor_units, move_id) values
    (gen_random_uuid(), %1$L, %2$L, 'adjust', -5000, %4$L),
    (gen_random_uuid(), %1$L, %3$L, 'adjust', 5000, %4$L)$$,
  current_setting('test.home'), current_setting('test.food'), current_setting('test.fun'), current_setting('test.move')),
  'money moves between envelopes in one statement');

select pg_temp.sign_in('bbbbbbbb-0000-0000-0000-00000000000b');
select is((select count(*) from envelope_entries), 0::bigint, 'someone outside the household sees none');
select throws_ok($$select pg_temp.entry('start', 'food', 1, '2026-12-15')$$, '42501', null,
  'and cannot add to them');

select pg_temp.sign_in('aaaaaaaa-0000-0000-0000-00000000000a');
delete from categories where id = current_setting('test.fun')::uuid;
select is((select count(*) from envelope_entries where category_id = current_setting('test.fun')::uuid), 0::bigint,
  'deleting a category empties its envelope');

select * from finish();
rollback;
