-- Monthly partner settlements, as decided in ADR-006: each member period's gym
-- share is split between the gyms that member visited. Uses made-up rows and
-- a past month (January 2026). Everything is rolled back.

begin;

select plan(37);

-- A, B, C, E: members. D: administrator.
insert into auth.users (id, email) values
  ('f0000000-0000-0000-0000-00000000000a', 'st-a@example.test'),
  ('f0000000-0000-0000-0000-00000000000b', 'st-b@example.test'),
  ('f0000000-0000-0000-0000-00000000000c', 'st-c@example.test'),
  ('f0000000-0000-0000-0000-00000000000d', 'st-d@example.test'),
  ('f0000000-0000-0000-0000-00000000000e', 'st-e@example.test');
insert into public.admins (id) values ('f0000000-0000-0000-0000-00000000000d');

insert into public.plans (id, name, price) values
  ('f2000000-0000-0000-0000-000000000001', 'Settlement Test Plan', 300);

-- Partner One has branches X1 and X2. Partner Two has branch Y.
insert into public.partners (id, legal_name, status) values
  ('f3000000-0000-0000-0000-000000000001', 'Settle Partner One', 'active'),
  ('f3000000-0000-0000-0000-000000000002', 'Settle Partner Two', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('f4000000-0000-0000-0000-000000000001', 'f3000000-0000-0000-0000-000000000001', 'X1', 'Dubai', '1 Test Street', 'approved'),
  ('f4000000-0000-0000-0000-000000000002', 'f3000000-0000-0000-0000-000000000001', 'X2', 'Dubai', '2 Test Street', 'approved'),
  ('f4000000-0000-0000-0000-000000000003', 'f3000000-0000-0000-0000-000000000002', 'Y', 'Abu Dhabi', '3 Test Street', 'approved');

-- Periods ending in January 2026 (UAE time): A, B and C. E ends in February.
-- A's amount is copied from the plan. B's is given. C is lapsed with no visits.
insert into public.subscriptions (id, member_id, plan_id, amount_aed, status, period_start, period_end) values
  ('f5000000-0000-0000-0000-00000000000a', 'f0000000-0000-0000-0000-00000000000a',
   'f2000000-0000-0000-0000-000000000001', null, 'active',
   '2025-12-20 00:00+04', '2026-01-20 00:00+04'),
  ('f5000000-0000-0000-0000-00000000000b', 'f0000000-0000-0000-0000-00000000000b',
   null, 100, 'active',
   '2026-01-01 00:00+04', '2026-01-31 00:00+04'),
  ('f5000000-0000-0000-0000-00000000000c', 'f0000000-0000-0000-0000-00000000000c',
   'f2000000-0000-0000-0000-000000000001', null, 'lapsed',
   '2025-12-15 00:00+04', '2026-01-15 00:00+04'),
  ('f5000000-0000-0000-0000-00000000000e', 'f0000000-0000-0000-0000-00000000000e',
   'f2000000-0000-0000-0000-000000000001', null, 'active',
   '2026-01-10 00:00+04', '2026-02-10 00:00+04');

-- A: X1 on 6 UAE days (a second scan on 3 January, and 5 and 6 January are one
-- UTC day but two UAE days), Y on 2 days, and one visit after the period.
-- B: one visit each at X1, X2 and Y. E: one visit at X1.
insert into public.check_ins (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id)
select v.member_id::uuid, v.location_id::uuid, v.at::timestamptz, 'qr',
       'f0000000-0000-0000-0000-0000000000ff', gen_random_uuid()
from (values
  ('f0000000-0000-0000-0000-00000000000a', 'f4000000-0000-0000-0000-000000000001', '2026-01-02 10:00+04'),
  ('f0000000-0000-0000-0000-00000000000a', 'f4000000-0000-0000-0000-000000000001', '2026-01-03 10:00+04'),
  ('f0000000-0000-0000-0000-00000000000a', 'f4000000-0000-0000-0000-000000000001', '2026-01-03 18:00+04'),
  ('f0000000-0000-0000-0000-00000000000a', 'f4000000-0000-0000-0000-000000000001', '2026-01-04 10:00+04'),
  ('f0000000-0000-0000-0000-00000000000a', 'f4000000-0000-0000-0000-000000000001', '2026-01-05 23:30+04'),
  ('f0000000-0000-0000-0000-00000000000a', 'f4000000-0000-0000-0000-000000000001', '2026-01-06 00:10+04'),
  ('f0000000-0000-0000-0000-00000000000a', 'f4000000-0000-0000-0000-000000000001', '2026-01-07 10:00+04'),
  ('f0000000-0000-0000-0000-00000000000a', 'f4000000-0000-0000-0000-000000000003', '2026-01-08 10:00+04'),
  ('f0000000-0000-0000-0000-00000000000a', 'f4000000-0000-0000-0000-000000000003', '2026-01-09 10:00+04'),
  ('f0000000-0000-0000-0000-00000000000a', 'f4000000-0000-0000-0000-000000000003', '2026-01-25 10:00+04'),
  ('f0000000-0000-0000-0000-00000000000b', 'f4000000-0000-0000-0000-000000000001', '2026-01-10 10:00+04'),
  ('f0000000-0000-0000-0000-00000000000b', 'f4000000-0000-0000-0000-000000000002', '2026-01-11 10:00+04'),
  ('f0000000-0000-0000-0000-00000000000b', 'f4000000-0000-0000-0000-000000000003', '2026-01-12 10:00+04'),
  ('f0000000-0000-0000-0000-00000000000e', 'f4000000-0000-0000-0000-000000000001', '2026-01-15 10:00+04')
) as v(member_id, location_id, at);

-- 1. The plan price is copied onto the period when it is created.
select is((select amount_aed from public.subscriptions where id = 'f5000000-0000-0000-0000-00000000000a'),
  300.00::numeric, 'the plan price is copied onto a new period');

-- 2-3. Signed-out users get nothing.
select ok(not has_function_privilege('anon', 'public.admin_calculate_settlement(date)', 'execute'),
  'anon cannot calculate settlements');
select ok(not has_table_privilege('anon', 'public.settlements', 'select'),
  'anon cannot read settlements');

-- 4-6. A member cannot read or run anything.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$select count(*) from public.settlement_lines$$,
  '42501', null, 'a member cannot read settlement lines');
select throws_ok($$select public.admin_calculate_settlement('2026-01-01')$$,
  '42501', 'not_admin', 'a member cannot calculate a settlement');
select throws_ok($$select public.admin_set_gym_share(70)$$,
  '42501', 'not_admin', 'a member cannot set the gyms'' share');

-- 7. An administrator without the second sign-in step is refused.
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal1"}', true);
select throws_ok($$select public.admin_calculate_settlement('2026-01-01')$$,
  '42501', 'second_step_required', 'calculating needs the second sign-in step');

select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal2"}', true);

-- 8-12. The gyms' share must be set, and be a sensible percentage.
select is(public.admin_gym_share(), null::numeric, 'the gyms'' share starts unset');
select throws_ok($$select public.admin_calculate_settlement('2026-01-01')$$,
  'P0001', 'share_not_set', 'nothing is calculated before the share is set');
select throws_ok($$select public.admin_set_gym_share(0)$$,
  'P0001', 'invalid_share', 'a share of 0 is refused');
select throws_ok($$select public.admin_set_gym_share(150)$$,
  'P0001', 'invalid_share', 'a share over 100 is refused');
select lives_ok($$select public.admin_set_gym_share(70)$$, 'an administrator sets the share to 70%');

-- 13. A month that is not over cannot be calculated.
select throws_ok($$select public.admin_calculate_settlement(current_date)$$,
  'P0001', 'month_not_over', 'the current month cannot be calculated');

-- 14. January 2026 is calculated. Any day of the month means that month.
select set_config('test.run', public.admin_calculate_settlement('2026-01-17')::text, true);
select results_eq(
  $$select month, status, gym_share_percent from public.admin_settlement_run('2026-01-01')$$,
  $$values ('2026-01-01'::date, 'draft'::text, 70.00::numeric)$$,
  'a draft run is created for January with the share it used');

-- 15-20. Checked directly in the tables.
reset role;

select results_eq(
  $$select g.name, l.paid_visits, l.amount
      from public.settlement_lines l
      join public.settlement_memberships m on m.id = l.membership_id
      join public.gym_locations g on g.id = l.gym_location_id
      where m.subscription_id = 'f5000000-0000-0000-0000-00000000000a'
      order by g.name$$,
  $$values ('X1'::text, 6, 157.50::numeric), ('Y'::text, 2, 52.50::numeric)$$,
  'the ADR example: AED 300 at 70% splits 157.50 and 52.50, one visit per UAE day');

select results_eq(
  $$select g.name, l.amount
      from public.settlement_lines l
      join public.settlement_memberships m on m.id = l.membership_id
      join public.gym_locations g on g.id = l.gym_location_id
      where m.subscription_id = 'f5000000-0000-0000-0000-00000000000b'
      order by g.name$$,
  $$values ('X1'::text, 23.34::numeric), ('X2'::text, 23.33::numeric), ('Y'::text, 23.33::numeric)$$,
  'the leftover fils go to the earliest visit when visits are equal');

select is(
  (select count(*)::int from public.settlement_memberships m
     where m.run_id = current_setting('test.run')::uuid
       and m.gym_share <> (select coalesce(sum(l.amount), 0) from public.settlement_lines l
                             where l.membership_id = m.id)
       and m.paid_visits > 0),
  0, 'every period''s lines add up exactly to its gym share');

select results_eq(
  $$select amount_aed, gym_share, paid_visits,
           (select count(*)::int from public.settlement_lines l where l.membership_id = m.id)
      from public.settlement_memberships m
      where m.subscription_id = 'f5000000-0000-0000-0000-00000000000c'$$,
  $$values (300.00::numeric, 210.00::numeric, 0, 0)$$,
  'a lapsed period with no visits is counted but pays no gym');

select is(
  (select count(*)::int from public.settlement_memberships
     where subscription_id = 'f5000000-0000-0000-0000-00000000000e'),
  0, 'a period ending in February is not in January');

select ok(exists (
  select 1 from public.audit_log
    where entity = 'settlement_runs' and action = 'INSERT'
      and entity_id = current_setting('test.run')::uuid),
  'the calculation is logged');

-- 21-24. The administrator's view of the run.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal2"}', true);

select results_eq(
  $$select legal_name, paid_visits, net_amount
      from public.admin_settlement_partners(current_setting('test.run')::uuid)
      where legal_name like 'Settle Partner%' order by legal_name$$,
  $$values ('Settle Partner One'::text, 8, 204.17::numeric),
           ('Settle Partner Two'::text, 3, 75.83::numeric)$$,
  'each partner''s total adds up its branches');

select results_eq(
  $$select memberships, memberships_without_visits, collected, gyms_total, platform_kept
      from public.admin_settlement_run('2026-01-01')$$,
  $$values (3, 1, 700.00::numeric, 280.00::numeric, 420.00::numeric)$$,
  'the run summary shows what was collected, paid to gyms and kept');

select is(
  (select count(*)::int from public.admin_settlement_run('2025-11-01')),
  0, 'a month never calculated has no run');

select throws_ok($$select public.admin_approve_settlement(gen_random_uuid())$$,
  'P0001', 'not_found', 'an unknown run cannot be approved');

-- 25-26. A later price change does not change the result.
reset role;
update public.plans set price = 999 where id = 'f2000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal2"}', true);

select is(public.admin_calculate_settlement('2026-01-01')::text, current_setting('test.run'),
  'calculating a draft again keeps the same run');
select results_eq(
  $$select legal_name, paid_visits, net_amount
      from public.admin_settlement_partners(current_setting('test.run')::uuid)
      where legal_name like 'Settle Partner%' order by legal_name$$,
  $$values ('Settle Partner One'::text, 8, 204.17::numeric),
           ('Settle Partner Two'::text, 3, 75.83::numeric)$$,
  'calculating again after a plan price change gives the same result');

-- 27. A member cannot see the results either.
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$select * from public.admin_settlement_partners(current_setting('test.run')::uuid)$$,
  '42501', 'not_admin', 'a member cannot read settlement results');

-- 28-31. Approving locks the run.
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$select public.admin_approve_settlement(current_setting('test.run')::uuid)$$,
  'an administrator approves the run');
select results_eq(
  $$select status from public.admin_settlement_run('2026-01-01')$$,
  $$values ('approved'::text)$$, 'the run is approved');
select throws_ok($$select public.admin_calculate_settlement('2026-01-01')$$,
  'P0001', 'already_approved', 'an approved month cannot be calculated again');
select throws_ok($$select public.admin_approve_settlement(current_setting('test.run')::uuid)$$,
  'P0001', 'already_approved', 'a run cannot be approved twice');

-- 32. Changing the share later does not change an approved run.
select public.admin_set_gym_share(50);
select results_eq(
  $$select gym_share_percent, gyms_total from public.admin_settlement_run('2026-01-01')$$,
  $$values (70.00::numeric, 280.00::numeric)$$,
  'an approved run keeps its share and totals');

-- 33. February picks up E only. A period is never counted twice.
select set_config('test.feb', public.admin_calculate_settlement('2026-02-01')::text, true);
select results_eq(
  $$select memberships, collected from public.admin_settlement_run('2026-02-01')$$,
  $$values (1, 300.00::numeric)$$,
  'February counts only the period that ended in February');

-- 34-36. Even the database owner cannot change an approved run's records.
reset role;
select throws_ok(
  $$update public.settlement_lines set amount = 0 where run_id = current_setting('test.run')::uuid$$,
  'P0001', 'already_approved', 'approved lines cannot be changed');
select throws_ok(
  $$delete from public.settlements where run_id = current_setting('test.run')::uuid$$,
  'P0001', 'already_approved', 'approved partner totals cannot be deleted');
select throws_ok(
  $$update public.settlement_runs set gym_share_percent = 1 where id = current_setting('test.run')::uuid$$,
  'P0001', 'already_approved', 'an approved run cannot be changed');

-- 37. The approval is logged.
select ok(exists (
  select 1 from public.audit_log
    where entity = 'settlement_runs' and action = 'UPDATE'
      and entity_id = current_setting('test.run')::uuid
      and after ->> 'status' = 'approved'),
  'the approval is logged');

select * from finish();

rollback;
