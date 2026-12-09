-- A member's email mirrors their sign-in email, so clients must not change it.
-- Uses a synthetic test account only. Everything runs in a transaction and is rolled back.

begin;

select plan(4);

insert into auth.users (id, email) values
  ('66666666-6666-6666-6666-666666666666', 'email-check@example.test');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"66666666-6666-6666-6666-666666666666","role":"authenticated"}', true);

select throws_ok(
  $$update public.members set email = 'other@example.test'$$,
  '42501',
  null,
  'a member cannot change the email in their own row'
);

update public.members set full_name = 'New Name', emirate_of_residence = 'Dubai';

select is(
  (select full_name from public.members),
  'New Name',
  'a member can still change their name'
);

select is(
  (select emirate_of_residence from public.members),
  'Dubai',
  'a member can still change their Emirate'
);

select is(
  (select email from public.members),
  'email-check@example.test',
  'the email is unchanged'
);

select * from finish();

rollback;
