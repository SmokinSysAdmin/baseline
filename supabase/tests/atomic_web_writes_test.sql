-- The website's one-step changes: setup, deleting an account or a category,
-- and saving a budget. Same sign-in approach as household_ledger_test.sql.

begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(20);

insert into auth.users (id, email, aud, role) values
  ('44444444-4444-4444-4444-444444444444', 'kim@example.com', 'authenticated', 'authenticated'),
  ('55555555-5555-5555-5555-555555555555', 'lee@example.com', 'authenticated', 'authenticated');

create function pg_temp.sign_in(uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;

select pg_temp.sign_in('44444444-4444-4444-4444-444444444444');
select set_config('test.home', public.create_household('Kim family', false)::text, true);

-- ---------------------------------------------------------------- setup
select throws_ok(
  format($$select public.complete_household_setup(%L::uuid, '[]', '[]')$$, current_setting('test.home')),
  'P0001', 'Add at least one account to start.', 'setup needs an account');

select lives_ok(
  format($$select public.complete_household_setup(%L::uuid,
    '[{"name":"Cash","kind":"cash","opening_balance_minor_units":5000,"currency_code":"CAD","symbol_name":"banknote.fill","color_hex":"#0F5257"},
      {"name":"Visa","kind":"card","opening_balance_minor_units":-12000,"currency_code":"CAD","symbol_name":"creditcard.fill","color_hex":"#3C6296"}]',
    '[{"name":"Groceries","kind":"expense","symbol_name":"cart.fill","color_hex":"#1F6F78","sort_index":0},
      {"name":"Pay","kind":"income","symbol_name":"briefcase.fill","color_hex":"#2F7D5B","sort_index":20}]')$$,
    current_setting('test.home')),
  'setup saves accounts and categories');
select is((select count(*)::int from accounts where household_id = current_setting('test.home')::uuid), 2, 'two accounts');
select is((select sort_index from accounts where name = 'Visa'), 1, 'accounts keep their order');
select is((select count(*)::int from categories where household_id = current_setting('test.home')::uuid), 3,
  'two categories plus Uncategorized');
select throws_ok(
  format($$select public.complete_household_setup(%L::uuid,
    '[{"name":"Again","kind":"cash","opening_balance_minor_units":0,"currency_code":"CAD","symbol_name":"banknote.fill","color_hex":"#0F5257"}]', '[]')$$,
    current_setting('test.home')),
  'P0001', 'This household is already set up.', 'setup cannot run twice');
select throws_ok(
  $$select public.complete_household_setup(gen_random_uuid(),
    '[{"name":"X","kind":"cash","opening_balance_minor_units":0,"currency_code":"CAD","symbol_name":"x","color_hex":"#0F5257"}]', '[]')$$,
  '42501', 'Not a member of this household', 'setup refuses other households');

select set_config('test.cash', (select id::text from accounts where name = 'Cash'), true);
select set_config('test.visa', (select id::text from accounts where name = 'Visa'), true);
select set_config('test.groceries', (select id::text from categories where name = 'Groceries'), true);
select set_config('test.pay', (select id::text from categories where name = 'Pay'), true);

insert into transactions (id, household_id, amount_minor_units, kind, date, currency_code, account_id, category_id)
values (gen_random_uuid(), current_setting('test.home')::uuid, 1500, 'expense', now(), 'CAD',
        current_setting('test.visa')::uuid, current_setting('test.groceries')::uuid);

-- ---------------------------------------------------------------- budgets
select set_config('test.budget', gen_random_uuid()::text, true);
select lives_ok(
  format($$select public.save_budget(%L::uuid, %L::uuid, 'Monthly', 2027, 1, null, null, true, null, '#0F5257',
    %L::jsonb)$$, current_setting('test.home'), current_setting('test.budget'),
    json_build_array(json_build_object('category_id', current_setting('test.groceries'), 'limit_minor_units', 40000))),
  'a budget is created with its limits');
select set_config('test.limit', (select id::text from budget_limits where budget_id = current_setting('test.budget')::uuid), true);
select lives_ok(
  format($$select public.save_budget(%L::uuid, %L::uuid, 'Renamed', 2027, 1, null, null, true, null, '#0F5257',
    %L::jsonb)$$, current_setting('test.home'), current_setting('test.budget'),
    json_build_array(json_build_object('category_id', current_setting('test.groceries'), 'limit_minor_units', 45000))),
  'and updated');
select is((select name from budgets where id = current_setting('test.budget')::uuid), 'Renamed', 'the budget is renamed');
select is((select id::text || ':' || limit_minor_units from budget_limits where budget_id = current_setting('test.budget')::uuid),
  current_setting('test.limit') || ':45000', 'a kept limit is updated in place, keeping its id');
select throws_ok(
  format($$insert into budget_limits (id, household_id, budget_id, category_id, limit_minor_units)
    values (gen_random_uuid(), %L::uuid, %L::uuid, %L::uuid, 1)$$,
    current_setting('test.home'), current_setting('test.budget'), current_setting('test.groceries')),
  '23505', null, 'a budget has at most one limit per category');

-- ---------------------------------------------------------------- categories
select lives_ok(
  format('select public.delete_category_moving(%L::uuid, null)', current_setting('test.groceries')),
  'a category is deleted');
select is((select c.name from transactions t join categories c on c.id = t.category_id
           where t.household_id = current_setting('test.home')::uuid), 'Uncategorized',
  'its entries move to Uncategorized');
select is((select count(*)::int from budget_limits where budget_id = current_setting('test.budget')::uuid), 0,
  'and its budget limits go with it');

-- ---------------------------------------------------------------- accounts
select lives_ok(
  format('select public.delete_account_moving(%L::uuid, %L::uuid)', current_setting('test.visa'), current_setting('test.cash')),
  'an account is deleted, moving its entries');
select is((select account_id::text from transactions where household_id = current_setting('test.home')::uuid),
  current_setting('test.cash'), 'its entries now belong to the destination');
select throws_ok(
  format('select public.delete_account_moving(%L::uuid, %L::uuid)', current_setting('test.cash'), current_setting('test.cash')),
  'P0001', 'Choose a different account to move these transactions to.', 'an account cannot move entries to itself');
select lives_ok(
  format('select public.delete_account_moving(%L::uuid, null)', current_setting('test.cash')),
  'an account can be deleted with its entries');
select is((select count(*)::int from transactions where household_id = current_setting('test.home')::uuid), 0,
  'and they are gone');

select * from finish();
rollback;
