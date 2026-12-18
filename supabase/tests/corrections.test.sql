-- Corrections to an approved month. The locked month never changes: the
-- correction joins a later month's calculation (ADR-006, rule 6). Uses made-up
-- rows and past months. Everything is rolled back.

begin;

select plan(49);

-- A: administrator. O1 owns Partner One, O2 owns Partner Two. M: member.
insert into auth.users (id, email) values
  ('c7000000-0000-0000-0000-00000000000a', 'co-a@example.test'),
  ('c7000000-0000-0000-0000-000000000001', 'co-o1@example.test'),
  ('c7000000-0000-0000-0000-000000000002', 'co-o2@example.test'),
  ('c7000000-0000-0000-0000-00000000000e', 'co-m@example.test');
insert into public.admins (id) values ('c7000000-0000-0000-0000-00000000000a');
insert into public.partners (id, legal_name, status) values
  ('c7100000-0000-0000-0000-000000000001', 'Correct Partner One', 'active'),
  ('c7100000-0000-0000-0000-000000000002', 'Correct Partner Two', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('c7200000-0000-0000-0000-000000000001', 'c7100000-0000-0000-0000-000000000001', 'C1', 'Dubai', '1 Test Street', 'approved'),
  ('c7200000-0000-0000-0000-000000000002', 'c7100000-0000-0000-0000-000000000002', 'C2', 'Dubai', '2 Test Street', 'approved');
insert into public.partner_owners (user_id, partner_id) values
  ('c7000000-0000-0000-0000-000000000001', 'c7100000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000002', 'c7100000-0000-0000-0000-000000000002');

-- At 70%: January pays 105 to each gym. February and March pay 70 to One only.
insert into public.subscriptions (member_id, amount_aed, status, period_start, period_end) values
  ('c7000000-0000-0000-0000-00000000000e', 300, 'lapsed', '2025-12-20 00:00+04', '2026-01-20 00:00+04'),
  ('c7000000-0000-0000-0000-00000000000e', 100, 'lapsed', '2026-01-20 00:00+04', '2026-02-20 00:00+04'),
  ('c7000000-0000-0000-0000-00000000000e', 100, 'lapsed', '2026-02-20 00:00+04', '2026-03-20 00:00+04');
insert into public.check_ins (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id)
select 'c7000000-0000-0000-0000-00000000000e', v.l::uuid, v.at::timestamptz, 'qr',
       'c7000000-0000-0000-0000-0000000000ff', gen_random_uuid()
from (values
  ('c7200000-0000-0000-0000-000000000001', '2026-01-02 10:00+04'),
  ('c7200000-0000-0000-0000-000000000002', '2026-01-03 10:00+04'),
  ('c7200000-0000-0000-0000-000000000001', '2026-02-02 10:00+04'),
  ('c7200000-0000-0000-0000-000000000001', '2026-03-02 10:00+04')
) as v(l, at);

-- 1-6. Closed to everyone but administrators.
select ok(not has_function_privilege('anon', 'public.admin_add_correction(uuid, date, numeric, text)', 'execute'),
  'anon cannot add a correction');
select ok(not has_function_privilege('anon', 'public.owner_corrections()', 'execute'),
  'anon cannot read corrections');
select ok(not has_table_privilege('authenticated', 'public.settlement_corrections', 'select, insert, update, delete'),
  'signed-in users have no access to the corrections table');
select ok(not has_table_privilege('authenticated', 'public.settlement_correction_lines', 'select, insert, update, delete'),
  'signed-in users have no access to the correction lines');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c7000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select throws_ok(
  $$select public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-01', 25, 'Mine')$$,
  '42501', 'not_admin', 'an owner cannot add a correction');
select set_config('request.jwt.claims', '{"sub":"c7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal1"}', true);
select throws_ok(
  $$select public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-01', 25, 'Missed')$$,
  '42501', 'second_step_required', 'adding needs the second sign-in step');

-- January is approved. February is a draft, calculated without corrections.
select set_config('request.jwt.claims', '{"sub":"c7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select public.admin_set_gym_share(70);
select public.admin_approve_settlement(public.admin_calculate_settlement('2026-01-01'));
select set_config('test.feb', public.admin_calculate_settlement('2026-02-01')::text, true);

-- 7. Without corrections, the amounts are what they always were.
select results_eq(
  $$select legal_name, gross_amount, corrections_amount, net_amount
      from public.admin_settlement_partners(current_setting('test.feb')::uuid)$$,
  $$values ('Correct Partner One'::text, 70.00::numeric, 0.00::numeric, 70.00::numeric)$$,
  'a month without corrections is unchanged');

-- 8-16. Bad values are refused.
select throws_ok(
  $$select public.admin_add_correction(gen_random_uuid(), '2026-01-01', 25, 'Missed')$$,
  'P0001', 'not_found', 'an unknown business is refused');
select throws_ok(
  $$select public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-02-01', 25, 'Missed')$$,
  'P0001', 'month_not_approved', 'a draft month cannot be corrected');
select throws_ok(
  $$select public.admin_add_correction('c7100000-0000-0000-0000-000000000001', null, 25, 'Missed')$$,
  'P0001', 'month_not_approved', 'a missing month is refused');
select throws_ok(
  $$select public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-01', 0, 'Missed')$$,
  'P0001', 'invalid_amount', 'a zero amount is refused');
select throws_ok(
  $$select public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-01', 1.005, 'Missed')$$,
  'P0001', 'invalid_amount', 'parts of a fils are refused');
select throws_ok(
  $$select public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-01', 25, '  ')$$,
  'P0001', 'invalid_reason', 'a missing reason is refused');
select throws_ok(
  $$select public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-01', 25, repeat('a', 201))$$,
  'P0001', 'invalid_reason', 'a very long reason is refused');
select throws_ok(
  $$select public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-01', 25, 'AE00 0000 0000 0000 0000 000')$$,
  'P0001', 'looks_like_iban', 'an account number is refused');
select throws_ok(
  $$select public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-01', 25, 'Pay to GB82 WEST 1234 5698 7654 32')$$,
  'P0001', 'looks_like_iban', 'an IBAN from another country is refused');
select throws_ok(
  $$select public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-01', -105.01, 'Overpaid')$$,
  'P0001', 'too_much', 'a deduction cannot be more than the month paid');

-- 17-19. Adding. The existing draft must be calculated again before approval.
select lives_ok(
  $$select set_config('test.c1', public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-15', 25, ' Visits missed ')::text, true)$$,
  'an administrator adds a correction, with any day of the month');
select is((select needs_recalculation from public.admin_settlement_run('2026-02-01')), true,
  'the draft is marked as out of date');
select throws_ok($$select public.admin_approve_settlement(current_setting('test.feb')::uuid)$$,
  'P0001', 'calculate_again', 'an out-of-date draft cannot be approved');

-- 20-22. Calculating again adds it. Doing it twice gives the same result.
select public.admin_calculate_settlement('2026-02-01');
select results_eq(
  $$select gross_amount, corrections_amount, net_amount
      from public.admin_settlement_partners(current_setting('test.feb')::uuid)$$,
  $$values (70.00::numeric, 25.00::numeric, 95.00::numeric)$$,
  'the correction is added to what the gym is owed');
select public.admin_calculate_settlement('2026-02-01');
select results_eq(
  $$select corrections_amount, net_amount from public.admin_settlement_partners(current_setting('test.feb')::uuid)$$,
  $$values (25.00::numeric, 95.00::numeric)$$,
  'calculating again does not add it twice');
select results_eq(
  $$select amount, used, waiting from public.admin_list_corrections()
      where id = current_setting('test.c1')::uuid$$,
  $$values (25.00::numeric, 0.00::numeric, 25.00::numeric)$$,
  'it counts as waiting until the month is approved');

-- 23-26. A gym with no visits in the month, and a deduction bigger than is owed.
select set_config('test.c2', public.admin_add_correction('c7100000-0000-0000-0000-000000000002', '2026-01-01', 10, 'Desk error')::text, true);
select set_config('test.c3', public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-01', -120, 'Counted twice')::text, true);
select throws_ok(
  $$select public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-01', -10.01, 'More')$$,
  'P0001', 'too_much', 'deductions together cannot be more than the month paid');
select public.admin_calculate_settlement('2026-02-01');
select results_eq(
  $$select legal_name, paid_visits, gross_amount, corrections_amount, net_amount
      from public.admin_settlement_partners(current_setting('test.feb')::uuid)$$,
  $$values ('Correct Partner One'::text, 1, 70.00::numeric, -70.00::numeric, 0.00::numeric),
           ('Correct Partner Two'::text, 0, 0.00::numeric, 10.00::numeric, 10.00::numeric)$$,
  'a deduction stops at zero, and a gym with no visits still gets its correction');
select results_eq(
  $$select collected, gyms_total, corrections_total, platform_kept
      from public.admin_settlement_run('2026-02-01')$$,
  $$values (100.00::numeric, 70.00::numeric, -60.00::numeric, 90.00::numeric)$$,
  'corrections come out of, or go back to, the platform''s share');
select is((select needs_recalculation from public.admin_settlement_run('2026-02-01')), false,
  'the draft is up to date again');

-- 27. Owners see nothing while the month is a draft.
select set_config('request.jwt.claims', '{"sub":"c7000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.owner_corrections()), 0,
  'an owner does not see corrections in a draft month');

-- 28-30. Approving uses them.
select set_config('request.jwt.claims', '{"sub":"c7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$select public.admin_approve_settlement(current_setting('test.feb')::uuid)$$,
  'an up-to-date draft is approved');
select results_eq(
  $$select reason, amount, used, waiting from public.admin_list_corrections()
      where legal_name like 'Correct Partner%' order by amount$$,
  $$values ('Counted twice'::text, -120.00::numeric, -95.00::numeric, -25.00::numeric),
           ('Desk error'::text, 10.00::numeric, 10.00::numeric, 0.00::numeric),
           ('Visits missed'::text, 25.00::numeric, 25.00::numeric, 0.00::numeric)$$,
  'the rest of a deduction waits');
select throws_ok(
  $$select public.admin_record_payout(
      (select settlement_id from public.admin_settlement_partners(current_setting('test.feb')::uuid)
         where legal_name = 'Correct Partner One'),
      (now() at time zone 'Asia/Dubai')::date, 'REF-1')$$,
  'P0001', 'nothing_to_pay', 'a month that comes to zero cannot be paid');

-- 31-34. Each owner sees only their own, and never the waiting part.
select set_config('request.jwt.claims', '{"sub":"c7000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select results_eq(
  $$select month, gym_share_percent, partner_name, corrects_month, amount, reason
      from public.owner_corrections() order by amount$$,
  $$values ('2026-02-01'::date, 70.00::numeric, 'Correct Partner One'::text, '2026-01-01'::date, -95.00::numeric, 'Counted twice'::text),
           ('2026-02-01'::date, 70.00::numeric, 'Correct Partner One'::text, '2026-01-01'::date, 25.00::numeric, 'Visits missed'::text)$$,
  'an owner sees the amount, month and reason of their corrections');
select set_config('request.jwt.claims', '{"sub":"c7000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select results_eq(
  $$select amount, reason from public.owner_corrections()$$,
  $$values (10.00::numeric, 'Desk error'::text)$$,
  'another owner sees only theirs');
select set_config('request.jwt.claims', '{"sub":"c7000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal1"}', true);
select throws_ok($$select * from public.owner_corrections()$$,
  '42501', 'second_step_required', 'reading corrections needs the second sign-in step');
select set_config('request.jwt.claims', '{"sub":"c7000000-0000-0000-0000-00000000000e","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$select * from public.owner_corrections()$$,
  '42501', 'not_owner', 'a member cannot read corrections');

-- 35. The rest of the deduction comes off the next month.
select set_config('request.jwt.claims', '{"sub":"c7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select set_config('test.mar', public.admin_calculate_settlement('2026-03-01')::text, true);
select results_eq(
  $$select legal_name, gross_amount, corrections_amount, net_amount
      from public.admin_settlement_partners(current_setting('test.mar')::uuid)$$,
  $$values ('Correct Partner One'::text, 70.00::numeric, -25.00::numeric, 45.00::numeric)$$,
  'the rest of a deduction is taken the next month, and used corrections are not repeated');

-- 36-42. Withdrawing.
select set_config('test.c4', public.admin_add_correction('c7100000-0000-0000-0000-000000000001', '2026-01-01', 5, 'Typed wrong')::text, true);
select public.admin_calculate_settlement('2026-03-01');
select throws_ok($$select public.admin_withdraw_correction(current_setting('test.c4')::uuid, ' ')$$,
  'P0001', 'reason_required', 'withdrawing needs a reason');
select throws_ok($$select public.admin_withdraw_correction(gen_random_uuid(), 'Wrong')$$,
  'P0001', 'not_found', 'an unknown correction cannot be withdrawn');
select throws_ok($$select public.admin_withdraw_correction(current_setting('test.c3')::uuid, 'Wrong')$$,
  'P0001', 'already_used', 'a correction an approved month used cannot be withdrawn');
select lives_ok($$select public.admin_withdraw_correction(current_setting('test.c4')::uuid, 'Wrong amount')$$,
  'a waiting correction is withdrawn');
select throws_ok($$select public.admin_withdraw_correction(current_setting('test.c4')::uuid, 'Again')$$,
  'P0001', 'already_withdrawn', 'a correction is withdrawn once');
select throws_ok($$select public.admin_approve_settlement(current_setting('test.mar')::uuid)$$,
  'P0001', 'calculate_again', 'a draft that used a withdrawn correction cannot be approved');
select public.admin_calculate_settlement('2026-03-01');
select results_eq(
  $$select corrections_amount, net_amount from public.admin_settlement_partners(current_setting('test.mar')::uuid)$$,
  $$values (-25.00::numeric, 45.00::numeric)$$,
  'a withdrawn correction is left out');

-- 43. The corrected month itself never changed.
select results_eq(
  $$select legal_name, net_amount from public.admin_settlement_partners(
      (select id from public.admin_settlement_run('2026-01-01')))$$,
  $$values ('Correct Partner One'::text, 105.00::numeric), ('Correct Partner Two'::text, 105.00::numeric)$$,
  'the approved month keeps its amounts');

-- 44-47. Even the database owner cannot rewrite them.
reset role;
select throws_ok(
  $$update public.settlement_correction_lines set amount = 1 where run_id = current_setting('test.feb')::uuid$$,
  'P0001', 'already_approved', 'lines in an approved month cannot be changed');
select throws_ok(
  $$update public.settlement_corrections set amount = 1 where id = current_setting('test.c1')::uuid$$,
  'P0001', 'correction_locked', 'a correction cannot be edited');
select throws_ok(
  $$delete from public.settlement_corrections where id = current_setting('test.c4')::uuid$$,
  'P0001', 'correction_locked', 'a correction cannot be deleted');
select is(
  (select count(*)::int from public.settlements s
     where s.net_amount <> s.gross_amount - s.fees + s.corrections_amount
        or s.net_amount < 0
        or s.corrections_amount <> (select coalesce(sum(l.amount), 0) from public.settlement_correction_lines l
                                      where l.run_id = s.run_id and l.partner_id = s.partner_id)),
  0, 'every total adds up and none is below zero');

-- 48. Adding and withdrawing are logged.
select results_eq(
  $$select action from public.audit_log
      where entity = 'settlement_corrections' and entity_id = current_setting('test.c4')::uuid order by id$$,
  $$values ('INSERT'::text), ('UPDATE'::text)$$,
  'adding and withdrawing are logged');

select * from finish();

rollback;
