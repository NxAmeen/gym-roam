-- Row-level security tests for public.members.
-- Uses synthetic test accounts only. Everything runs in a transaction and is rolled back.

begin;

select plan(8);

-- Two synthetic auth users. The sign-up trigger creates their member rows.
insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'member-a@example.test'),
  ('22222222-2222-2222-2222-222222222222', 'member-b@example.test');

-- Set names as the owner role, for the checks below.
update public.members set full_name = 'Member A'
  where id = '11111111-1111-1111-1111-111111111111';
update public.members set full_name = 'Member B'
  where id = '22222222-2222-2222-2222-222222222222';

-- 1. Anonymous users have no read grant, so reading member rows is denied.
set local role anon;
select throws_ok(
  $$select count(*) from public.members$$,
  '42501',
  null,
  'anon cannot read member rows'
);

-- 2. Anonymous users cannot update rows.
select throws_ok(
  $$update public.members set full_name = 'Hacked'$$,
  '42501',
  null,
  'anon cannot update member rows'
);

-- 3. Anonymous users cannot insert rows.
select throws_ok(
  $$insert into public.members (id) values ('33333333-3333-3333-3333-333333333333')$$,
  '42501',
  null,
  'anon cannot insert member rows'
);

-- Member A is signed in from here on.
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

-- 4. Member A sees exactly one row.
select is(
  (select count(*)::int from public.members),
  1,
  'authenticated member sees only one row'
);

-- 5. The visible row is Member A's own.
select is(
  (select id::text from public.members),
  '11111111-1111-1111-1111-111111111111',
  'member A sees their own row'
);

-- 6. Member A can update their own row.
update public.members set full_name = 'Member A Updated'
  where id = '11111111-1111-1111-1111-111111111111';
select is(
  (select full_name from public.members),
  'Member A Updated',
  'member A can update their own row'
);

-- 7. Member A cannot update Member B's row. The statement affects no rows.
update public.members set full_name = 'Hacked'
  where id = '22222222-2222-2222-2222-222222222222';
reset role;
select is(
  (select full_name from public.members where id = '22222222-2222-2222-2222-222222222222'),
  'Member B',
  'member A cannot change member B row'
);

-- 8. Member A cannot insert a row, because no insert grant exists for authenticated users.
set local role authenticated;
select throws_ok(
  $$insert into public.members (id) values ('44444444-4444-4444-4444-444444444444')$$,
  '42501',
  null,
  'authenticated member cannot insert rows'
);

select * from finish();

rollback;
