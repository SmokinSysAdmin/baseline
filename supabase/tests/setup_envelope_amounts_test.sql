-- First-run setup fills the envelopes in the same step.

begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(8);

insert into auth.users (id, email, aud, role) values
  ('cccccccc-0000-0000-0000-00000000000c', 'cy@example.com', 'authenticated', 'authenticated');

create function pg_temp.sign_in(uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;

select pg_temp.sign_in('cccccccc-0000-0000-0000-00000000000c');
select set_config('test.home', public.create_household('Cy family', false)::text, true);

create function pg_temp.setup(categories jsonb, day date) returns void language sql as $$
  select public.complete_household_setup(current_setting('test.home')::uuid,
    '[{"name":"Cash","kind":"cash","opening_balance_minor_units":0,"currency_code":"CAD","symbol_name":"banknote.fill","color_hex":"#0F5257"}]',
    categories, day);
$$;

select throws_ok($$select pg_temp.setup('[
  {"name":"Pay","kind":"income","symbol_name":"x","color_hex":"#0F5257","sort_index":0,"starting_minor_units":100}]', '2026-12-24')$$,
  'P0001', 'Pay is an income category, so it has no envelope.', 'an income category takes no amount');
select throws_ok($$select pg_temp.setup('[
  {"name":"Rent","kind":"expense","symbol_name":"x","color_hex":"#0F5257","sort_index":0,"starting_minor_units":100}]', null)$$,
  '22023', null, 'amounts need a starting day');
select throws_ok(format($$select pg_temp.setup('[
  {"name":"Rent","kind":"expense","symbol_name":"x","color_hex":"#0F5257","sort_index":0,"starting_minor_units":100}]', %L)$$,
  current_date + 30), '22023', 'The starting day can''t be in the future.', 'the starting day cannot be in the future');
select is((select count(*)::int from accounts where household_id = current_setting('test.home')::uuid), 0,
  'a refused setup saves nothing');

select lives_ok($$select pg_temp.setup('[
  {"name":"Groceries","kind":"expense","symbol_name":"cart.fill","color_hex":"#1F6F78","sort_index":0,"starting_minor_units":45000},
  {"name":"Fun","kind":"expense","symbol_name":"x","color_hex":"#0F5257","sort_index":1,"starting_minor_units":-2500},
  {"name":"Gifts","kind":"expense","symbol_name":"x","color_hex":"#0F5257","sort_index":2},
  {"name":"Pay","kind":"income","symbol_name":"x","color_hex":"#0F5257","sort_index":3}]', '2026-12-24')$$,
  'setup saves categories with their amounts');
select is((select array_agg(c.name || '=' || e.amount_minor_units order by c.name) from envelope_entries e
  join categories c on c.id = e.category_id), array['Fun=-2500', 'Groceries=45000'],
  'each envelope with an amount starts with it');
select is((select array_agg(distinct e.as_of) from envelope_entries e), array['2026-12-24'::date],
  'and counts from the chosen day');

select is(
  (select count(*)::int from categories where household_id = current_setting('test.home')::uuid),
  5, 'all four categories are added, plus Uncategorized');

select * from finish();
rollback;
