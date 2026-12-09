-- Access rules for partners and gym_locations.
-- Members see only approved locations of active partners, and can change nothing.
-- Uses made-up rows only. Everything runs in a transaction and is rolled back.
-- Counts are limited to this file's ids, because seed data may also be present.

begin;

select plan(8);

insert into public.partners (id, legal_name, status) values
  ('a0000000-0000-0000-0000-000000000001', 'Test Active Partner', 'active'),
  ('a0000000-0000-0000-0000-000000000002', 'Test Suspended Partner', 'suspended'),
  ('a0000000-0000-0000-0000-000000000003', 'Test Pending Partner', 'pending');

insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('b0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'Visible', 'Dubai', 'Test street 1', 'approved'),
  ('b0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000001', 'Pending location', 'Dubai', 'Test street 2', 'pending'),
  ('b0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000001', 'Suspended location', 'Dubai', 'Test street 3', 'suspended'),
  ('b0000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000002', 'Suspended partner', 'Dubai', 'Test street 4', 'approved'),
  ('b0000000-0000-0000-0000-000000000005', 'a0000000-0000-0000-0000-000000000003', 'Pending partner', 'Dubai', 'Test street 5', 'approved');

-- 1. Signed-out users see nothing.
set local role anon;
select throws_ok(
  $$select name from public.gym_locations$$,
  '42501',
  null,
  'anon cannot read gym locations'
);

reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"77777777-7777-7777-7777-777777777777","role":"authenticated"}', true);

-- 2. Only the approved location of the active partner is visible.
select results_eq(
  $$select name from public.gym_locations where id::text like 'b0000000-%'$$,
  $$values ('Visible'::text)$$,
  'a member sees only approved locations of active partners'
);

-- 3. The partners table is closed to members.
select throws_ok(
  $$select legal_name from public.partners$$,
  '42501',
  null,
  'a member cannot read partners'
);

-- 4. Internal columns are not readable.
select throws_ok(
  $$select partner_id, status from public.gym_locations$$,
  '42501',
  null,
  'a member cannot read internal columns'
);

-- 5 to 7. No writes.
select throws_ok(
  $$insert into public.gym_locations (partner_id, name, emirate, address)
    values ('a0000000-0000-0000-0000-000000000001', 'X', 'Dubai', 'X')$$,
  '42501',
  null,
  'a member cannot add a location'
);

select throws_ok(
  $$update public.gym_locations set name = 'Hacked'$$,
  '42501',
  null,
  'a member cannot change a location'
);

select throws_ok(
  $$delete from public.gym_locations$$,
  '42501',
  null,
  'a member cannot remove a location'
);

-- 8. Suspending a partner hides its locations without removing them.
reset role;
update public.partners set status = 'suspended'
  where id = 'a0000000-0000-0000-0000-000000000001';
set local role authenticated;

select is_empty(
  $$select name from public.gym_locations where id::text like 'b0000000-%'$$,
  'suspending a partner hides its locations'
);

select * from finish();

rollback;
