-- Tests for the sign-up trigger that creates a members row.
-- Uses a synthetic test account only. Everything runs in a transaction and is rolled back.

begin;

select plan(6);

insert into auth.users (id, email) values
  ('55555555-5555-5555-5555-555555555555', 'new-member@example.test');

select is(
  (select count(*)::int from public.members where id = '55555555-5555-5555-5555-555555555555'),
  1,
  'a new auth user gets exactly one members row'
);

select is(
  (select email from public.members where id = '55555555-5555-5555-5555-555555555555'),
  'new-member@example.test',
  'the members row has the auth email'
);

select is(
  (select full_name from public.members where id = '55555555-5555-5555-5555-555555555555'),
  null,
  'no profile data beyond id and email is copied'
);

update auth.users set email = 'changed@example.test'
  where id = '55555555-5555-5555-5555-555555555555';

select is(
  (select count(*)::int from public.members where id = '55555555-5555-5555-5555-555555555555'),
  1,
  'updating the auth user creates no second row'
);

select ok(
  not has_function_privilege('anon', 'public.handle_new_user()', 'execute'),
  'anon cannot execute the trigger function'
);

select ok(
  not has_function_privilege('authenticated', 'public.handle_new_user()', 'execute'),
  'authenticated users cannot execute the trigger function'
);

select * from finish();

rollback;
