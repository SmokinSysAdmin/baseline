-- First-run setup: the person creating a household chooses its currency,
-- accounts and categories in the app, so the server no longer has to guess.
--
-- `create_household` gains `seed_defaults`. With `true` (the default, which
-- is what earlier app builds send) it behaves exactly as before. With `false`
-- it creates only the protected Uncategorized category, which every household
-- must have, and the app writes the user's own choices in one transaction.
-- A household with no accounts yet is one whose setup has not finished.

drop function public.create_household(text);

create function public.create_household(household_name text, seed_defaults boolean default true)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  new_id uuid;
begin
  if caller is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;

  insert into public.households (name, created_by)
  values (household_name, caller)
  returning id into new_id;

  insert into public.household_members (household_id, user_id, role)
  values (new_id, caller, 'owner');

  insert into public.categories (id, household_id, name, symbol_name, color_hex, kind, is_system, sort_index)
  values (gen_random_uuid(), new_id, 'Uncategorized', 'tag.fill', '#5C6B6E', 'both', true, 900);

  if not seed_defaults then
    return new_id;
  end if;

  insert into public.categories (id, household_id, name, symbol_name, color_hex, kind, is_system, sort_index)
  select gen_random_uuid(), new_id, c.name, c.symbol, c.color, c.kind, false, c.sort_index
  from (values
    ('Groceries', 'cart.fill', '#1F6F78', 'expense', 0),
    ('Eating Out', 'fork.knife', '#2A8B7A', 'expense', 1),
    ('Coffee & Snacks', 'cup.and.saucer.fill', '#C08A2E', 'expense', 2),
    ('Getting Around', 'bus', '#3C6296', 'expense', 3),
    ('Fuel & Parking', 'fuelpump.fill', '#7A4A86', 'expense', 4),
    ('Rent & Home', 'house.fill', '#2E7391', 'expense', 5),
    ('Power & Water', 'lightbulb.fill', '#A08A33', 'expense', 6),
    ('Phone & Internet', 'wifi', '#56508F', 'expense', 7),
    ('Health & Pharmacy', 'cross.case.fill', '#B14A55', 'expense', 8),
    ('Sport & Fitness', 'figure.walk', '#3E8F4E', 'expense', 9),
    ('Going Out', 'film.fill', '#9C4470', 'expense', 10),
    ('Clothes', 'tshirt.fill', '#C4722F', 'expense', 11),
    ('Pets', 'pawprint.fill', '#6E9440', 'expense', 12),
    ('Subscriptions', 'doc.text.fill', '#BB5A3C', 'expense', 13),
    ('Pay', 'briefcase.fill', '#2F7D5B', 'income', 20),
    ('Side Work', 'dollarsign.circle.fill', '#157F86', 'income', 21),
    ('Gifts & Refunds', 'gift.fill', '#D1A03A', 'income', 22)
  ) as c(name, symbol, color, kind, sort_index);

  insert into public.accounts (id, household_id, name, kind, currency_code, symbol_name, color_hex)
  values (gen_random_uuid(), new_id, 'Cash', 'cash', 'USD', 'banknote.fill', '#0F5257');

  return new_id;
end;
$$;

revoke execute on function public.create_household(text, boolean) from public, anon;
grant execute on function public.create_household(text, boolean) to authenticated;
