-- One import that adds categories and sets their envelopes' starting amounts.

begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(13);

insert into auth.users (id, email, aud, role) values
  ('aaaaaaaa-0000-0000-0000-00000000000a', 'ana@example.com', 'authenticated', 'authenticated'),
  ('bbbbbbbb-0000-0000-0000-00000000000b', 'bo@example.com', 'authenticated', 'authenticated');

create function pg_temp.sign_in(uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;

select pg_temp.sign_in('aaaaaaaa-0000-0000-0000-00000000000a');
select set_config('test.home', public.create_household('Ana family', false)::text, true);
insert into categories (id, household_id, name, kind, symbol_name, color_hex) values
  (gen_random_uuid(), current_setting('test.home')::uuid, 'Groceries', 'expense', 'cart.fill', '#1F6F78'),
  (gen_random_uuid(), current_setting('test.home')::uuid, 'Pay', 'income', 'dollarsign.circle.fill', '#1F6F78');

create function pg_temp.import(rows jsonb, day date default '2026-12-24')
returns jsonb language sql as $$
  select public.import_categories_with_envelopes(current_setting('test.home')::uuid, rows, day);
$$;

create function pg_temp.balance(category text) returns bigint language sql as $$
  select e.amount_minor_units from envelope_entries e join categories c on c.id = e.category_id
  where lower(c.name) = lower(category) and e.kind = 'start';
$$;

select is(pg_temp.import($$[
  {"name": "Clothing", "kind": "expense", "symbol_name": "tag.fill", "color_hex": "#1F6F78", "starting_minor_units": 12550},
  {"name": " groceries ", "starting_minor_units": 40000},
  {"name": "Gifts", "kind": "expense", "symbol_name": "tag.fill", "color_hex": "#1F6F78", "starting_minor_units": null},
  {"name": "clothing", "kind": "expense", "symbol_name": "tag.fill", "color_hex": "#1F6F78", "starting_minor_units": 1}
]$$), '{"categories": 2, "amounts": 2}'::jsonb, 'adds new categories and sets amounts, new and existing');
select is(pg_temp.balance('Clothing'), 12550::bigint, 'a new category gets its starting amount');
select is(pg_temp.balance('Groceries'), 40000::bigint, 'an existing category gets its starting amount');
select is((select count(*) from categories where lower(name) = 'groceries'), 1::bigint, 'an existing name is not added again');
select is((select count(*) from envelope_entries e join categories c on c.id = e.category_id where c.name = 'Gifts'),
  0::bigint, 'a row without an amount sets no envelope');
select is((select as_of from envelope_entries limit 1), '2026-12-24'::date, 'amounts count from the chosen day');

select is(pg_temp.import($$[{"name": "Groceries", "starting_minor_units": -2500}]$$),
  '{"categories": 0, "amounts": 1}'::jsonb, 'importing again resets an amount, which may be overspent');
select is((select array_agg(e.amount_minor_units order by e.amount_minor_units) from envelope_entries e
  join categories c on c.id = e.category_id where c.name = 'Groceries'), array[-2500, 40000]::bigint[],
  'a new starting amount is recorded beside the old one');

select throws_ok($$select pg_temp.import('[{"name": "Pay", "starting_minor_units": 100}, {"name": "Travel", "kind": "expense", "symbol_name": "tag.fill", "color_hex": "#1F6F78"}]')$$,
  'P0001', 'Pay is an income category, so it has no envelope.', 'an income category has no envelope');
select is((select count(*) from categories where name = 'Travel'), 0::bigint, 'and nothing else in that import was saved');

update categories set is_archived = true where name = 'Gifts';
select throws_ok($$select pg_temp.import('[{"name": "Gifts", "starting_minor_units": 100}]')$$,
  'P0001', 'Gifts is archived. Restore it before setting its envelope.', 'an archived category is refused');

select throws_ok($$select pg_temp.import('[{"name": "Clothing", "starting_minor_units": 1}]', null)$$,
  '22023', null, 'the starting day is required');

select pg_temp.sign_in('bbbbbbbb-0000-0000-0000-00000000000b');
select throws_ok($$select pg_temp.import('[{"name": "Clothing", "starting_minor_units": 1}]')$$,
  '42501', null, 'someone outside the household cannot import into it');

select * from finish();
rollback;
