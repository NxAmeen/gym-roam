-- Gym owners read their own approved monthly statements: paid visits and
-- amount per branch, and the gyms' share used. No drafts, no other business,
-- no member details. Uses made-up rows and past months. Everything is rolled back.

begin;

select plan(12);

-- A, B: members. D: administrator. O1 owns Partner One, O2 owns Partner Two.
insert into auth.users (id, email) values
  ('e0000000-0000-0000-0000-00000000000a', 'os-a@example.test'),
  ('e0000000-0000-0000-0000-00000000000b', 'os-b@example.test'),
  ('e0000000-0000-0000-0000-00000000000d', 'os-d@example.test'),
  ('e0000000-0000-0000-0000-000000000001', 'os-o1@example.test'),
  ('e0000000-0000-0000-0000-000000000002', 'os-o2@example.test');
insert into public.admins (id) values ('e0000000-0000-0000-0000-00000000000d');

insert into public.partners (id, legal_name, status) values
  ('e3000000-0000-0000-0000-000000000001', 'Statement Partner One', 'active'),
  ('e3000000-0000-0000-0000-000000000002', 'Statement Partner Two', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('e4000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', 'X1', 'Dubai', '1 Test Street', 'approved'),
  ('e4000000-0000-0000-0000-000000000002', 'e3000000-0000-0000-0000-000000000001', 'X2', 'Dubai', '2 Test Street', 'approved'),
  ('e4000000-0000-0000-0000-000000000003', 'e3000000-0000-0000-0000-000000000002', 'Y', 'Abu Dhabi', '3 Test Street', 'approved');
insert into public.partner_owners (user_id, partner_id) values
  ('e0000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001'),
  ('e0000000-0000-0000-0000-000000000002', 'e3000000-0000-0000-0000-000000000002');

-- A and B end in January 2026 (approved below). B's second period ends in
-- February 2026 (left as a draft).
insert into public.subscriptions (id, member_id, amount_aed, status, period_start, period_end) values
  ('e5000000-0000-0000-0000-00000000000a', 'e0000000-0000-0000-0000-00000000000a', 300, 'lapsed',
   '2025-12-20 00:00+04', '2026-01-20 00:00+04'),
  ('e5000000-0000-0000-0000-00000000000b', 'e0000000-0000-0000-0000-00000000000b', 100, 'lapsed',
   '2026-01-01 00:00+04', '2026-01-31 00:00+04'),
  ('e5000000-0000-0000-0000-0000000000bf', 'e0000000-0000-0000-0000-00000000000b', 100, 'active',
   '2026-01-31 00:00+04', '2026-02-28 00:00+04');

-- A: X1 on 6 UAE days, Y on 2. B: one each at X1, X2 and Y in January, and
-- X1 once in February.
insert into public.check_ins (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id)
select v.member_id::uuid, v.location_id::uuid, v.at::timestamptz, 'qr',
       'e0000000-0000-0000-0000-0000000000ff', gen_random_uuid()
from (values
  ('e0000000-0000-0000-0000-00000000000a', 'e4000000-0000-0000-0000-000000000001', '2026-01-02 10:00+04'),
  ('e0000000-0000-0000-0000-00000000000a', 'e4000000-0000-0000-0000-000000000001', '2026-01-03 10:00+04'),
  ('e0000000-0000-0000-0000-00000000000a', 'e4000000-0000-0000-0000-000000000001', '2026-01-04 10:00+04'),
  ('e0000000-0000-0000-0000-00000000000a', 'e4000000-0000-0000-0000-000000000001', '2026-01-05 10:00+04'),
  ('e0000000-0000-0000-0000-00000000000a', 'e4000000-0000-0000-0000-000000000001', '2026-01-06 10:00+04'),
  ('e0000000-0000-0000-0000-00000000000a', 'e4000000-0000-0000-0000-000000000001', '2026-01-07 10:00+04'),
  ('e0000000-0000-0000-0000-00000000000a', 'e4000000-0000-0000-0000-000000000003', '2026-01-08 10:00+04'),
  ('e0000000-0000-0000-0000-00000000000a', 'e4000000-0000-0000-0000-000000000003', '2026-01-09 10:00+04'),
  ('e0000000-0000-0000-0000-00000000000b', 'e4000000-0000-0000-0000-000000000001', '2026-01-10 10:00+04'),
  ('e0000000-0000-0000-0000-00000000000b', 'e4000000-0000-0000-0000-000000000002', '2026-01-11 10:00+04'),
  ('e0000000-0000-0000-0000-00000000000b', 'e4000000-0000-0000-0000-000000000003', '2026-01-12 10:00+04'),
  ('e0000000-0000-0000-0000-00000000000b', 'e4000000-0000-0000-0000-000000000001', '2026-02-10 10:00+04')
) as v(member_id, location_id, at);

-- 1. Signed-out users cannot call it.
select ok(not has_function_privilege('anon', 'public.owner_statements()', 'execute'),
  'anon cannot read statements');

set local role authenticated;

-- The administrator sets 70% and calculates January (still a draft).
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal2"}', true);
select public.admin_set_gym_share(70);
select set_config('test.jan', public.admin_calculate_settlement('2026-01-01')::text, true);

-- 2. An administrator who owns no gym is refused.
select throws_ok($$select * from public.owner_statements()$$,
  '42501', 'not_owner', 'an administrator who is not an owner is refused');

-- 3. A member is refused.
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$select * from public.owner_statements()$$,
  '42501', 'not_owner', 'a member is refused');

-- 4. An owner without the second sign-in step is refused.
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal1"}', true);
select throws_ok($$select * from public.owner_statements()$$,
  '42501', 'second_step_required', 'reading statements needs the second sign-in step');

-- 5. A draft month is not shown.
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.owner_statements()), 0,
  'an owner sees nothing while the month is a draft');

-- The administrator approves January and calculates February as a draft.
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal2"}', true);
select public.admin_approve_settlement(current_setting('test.jan')::uuid);
select public.admin_calculate_settlement('2026-02-01');

-- 6-9. Owner One sees January for X1 and X2 only.
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select results_eq(
  $$select month, gym_share_percent, partner_name, branch_name, paid_visits, amount
      from public.owner_statements()$$,
  $$values ('2026-01-01'::date, 70.00::numeric, 'Statement Partner One'::text, 'X1'::text, 7, 180.84::numeric),
           ('2026-01-01'::date, 70.00::numeric, 'Statement Partner One'::text, 'X2'::text, 1, 23.33::numeric)$$,
  'an owner sees each of their branches'' paid visits and amount for an approved month');
select is((select count(*)::int from public.owner_statements() where month = '2026-02-01'), 0,
  'a draft month stays hidden while an approved one shows');
select is((select count(*)::int from public.owner_statements() where branch_name = 'Y'), 0,
  'an owner does not see another business''s branch');
select ok((select bool_and(approved_at is not null) from public.owner_statements()),
  'each month shows when it was approved');

-- 10. Owner Two sees only Y.
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select results_eq(
  $$select branch_name, paid_visits, amount from public.owner_statements()$$,
  $$values ('Y'::text, 3, 75.83::numeric)$$,
  'the other owner sees only their own branch');

-- 11. A suspended business keeps its history.
reset role;
update public.partners set status = 'suspended' where id = 'e3000000-0000-0000-0000-000000000002';
set local role authenticated;
select is((select count(*)::int from public.owner_statements()), 1,
  'a suspended business still sees its approved statements');

-- 12. The settlement tables themselves stay closed to owners.
select throws_ok($$select count(*) from public.settlement_lines$$,
  '42501', null, 'an owner cannot read the settlement tables directly');

select * from finish();

rollback;
