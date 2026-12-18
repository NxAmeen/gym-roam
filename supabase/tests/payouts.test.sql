-- Administrators record that an approved month was paid to a gym business, in
-- full, with the date and bank reference. Mistakes are cancelled, never edited.
-- Owners see the date and reference of their own payouts. Uses made-up rows.
-- Everything is rolled back.

begin;

select plan(35);

-- A: administrator. O1 owns Partner One, O2 owns Partner Two. M: member.
insert into auth.users (id, email) values
  ('b7000000-0000-0000-0000-00000000000a', 'po-a@example.test'),
  ('b7000000-0000-0000-0000-000000000001', 'po-o1@example.test'),
  ('b7000000-0000-0000-0000-000000000002', 'po-o2@example.test'),
  ('b7000000-0000-0000-0000-00000000000e', 'po-m@example.test');
insert into public.admins (id) values ('b7000000-0000-0000-0000-00000000000a');
insert into public.partners (id, legal_name, status) values
  ('b7100000-0000-0000-0000-000000000001', 'Payout Partner One', 'active'),
  ('b7100000-0000-0000-0000-000000000002', 'Payout Partner Two', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('b7200000-0000-0000-0000-000000000001', 'b7100000-0000-0000-0000-000000000001', 'P1', 'Dubai', '1 Test Street', 'approved'),
  ('b7200000-0000-0000-0000-000000000002', 'b7100000-0000-0000-0000-000000000002', 'P2', 'Dubai', '2 Test Street', 'approved');
insert into public.partner_owners (user_id, partner_id) values
  ('b7000000-0000-0000-0000-000000000001', 'b7100000-0000-0000-0000-000000000001'),
  ('b7000000-0000-0000-0000-000000000002', 'b7100000-0000-0000-0000-000000000002');

-- AED 300 at 70%: one visit to each gym, so 105 each in January 2026.
insert into public.subscriptions (member_id, amount_aed, status, period_start, period_end) values
  ('b7000000-0000-0000-0000-00000000000e', 300, 'lapsed', '2025-12-20 00:00+04', '2026-01-20 00:00+04');
insert into public.check_ins (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id) values
  ('b7000000-0000-0000-0000-00000000000e', 'b7200000-0000-0000-0000-000000000001',
   '2026-01-02 10:00+04', 'qr', 'b7000000-0000-0000-0000-0000000000ff', gen_random_uuid()),
  ('b7000000-0000-0000-0000-00000000000e', 'b7200000-0000-0000-0000-000000000002',
   '2026-01-03 10:00+04', 'qr', 'b7000000-0000-0000-0000-0000000000ff', gen_random_uuid());

-- The run is approved during this test, so "today" is the approval day.
select set_config('test.today', (now() at time zone 'Asia/Dubai')::date::text, true);

-- 1-4. Nobody reaches the table or the functions without signing in.
select ok(not has_function_privilege('anon', 'public.admin_record_payout(uuid, date, text)', 'execute'),
  'anon cannot record a payout');
select ok(not has_function_privilege('anon', 'public.admin_cancel_payout(uuid, text)', 'execute'),
  'anon cannot cancel a payout');
select ok(not has_table_privilege('authenticated', 'public.payouts', 'select, insert, update, delete'),
  'signed-in users have no access to the payouts table');
select ok((select relrowsecurity from pg_class where oid = 'public.payouts'::regclass),
  'row-level security is on');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select public.admin_set_gym_share(70);
select set_config('test.run', public.admin_calculate_settlement('2026-01-01')::text, true);
select set_config('test.s1', (select settlement_id::text
  from public.admin_settlement_partners(current_setting('test.run')::uuid)
  where legal_name = 'Payout Partner One'), true);

-- 5. A draft month cannot be paid.
select throws_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date, 'REF-1')$$,
  'P0001', 'not_approved', 'a draft month cannot be paid');

select public.admin_approve_settlement(current_setting('test.run')::uuid);

-- 6-8. Only administrators with the second sign-in step.
select set_config('request.jwt.claims', '{"sub":"b7000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select throws_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date, 'REF-1')$$,
  '42501', 'not_admin', 'an owner cannot record their own payout');
select throws_ok($$select public.admin_cancel_payout(gen_random_uuid(), 'x')$$,
  '42501', 'not_admin', 'an owner cannot cancel a payout');
select set_config('request.jwt.claims', '{"sub":"b7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal1"}', true);
select throws_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date, 'REF-1')$$,
  '42501', 'second_step_required', 'recording needs the second sign-in step');

select set_config('request.jwt.claims', '{"sub":"b7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);

-- 9-16. Bad values are refused.
select throws_ok(
  $$select public.admin_record_payout(gen_random_uuid(), current_setting('test.today')::date, 'REF-1')$$,
  'P0001', 'not_found', 'an unknown settlement is refused');
select throws_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date + 1, 'REF-1')$$,
  'P0001', 'invalid_date', 'a future date is refused');
select throws_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date - 1, 'REF-1')$$,
  'P0001', 'invalid_date', 'a date before approval is refused');
select throws_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, null, 'REF-1')$$,
  'P0001', 'invalid_date', 'a missing date is refused');
select throws_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date, '   ')$$,
  'P0001', 'invalid_reference', 'an empty reference is refused');
select throws_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date, repeat('A', 101))$$,
  'P0001', 'invalid_reference', 'a very long reference is refused');
select throws_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date, 'AE000000000000000000000')$$,
  'P0001', 'looks_like_iban', 'an account number is refused');
select throws_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date, 'to ae00 0000 0000 0000 0000 000')$$,
  'P0001', 'looks_like_iban', 'an account number typed with spaces is refused');
select throws_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date, 'GB82 WEST 1234 5698 7654 32')$$,
  'P0001', 'looks_like_iban', 'an IBAN from another country is refused');

-- 17-19. Recording copies the full amount. A second one is refused.
select lives_ok(
  $$select set_config('test.p1', public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date, '  REF-1 ')::text, true)$$,
  'an administrator records a payout');
select results_eq(
  $$select legal_name, paid_visits, net_amount, payout_id, paid_on, payout_reference
      from public.admin_settlement_partners(current_setting('test.run')::uuid)$$,
  $$values ('Payout Partner One'::text, 1, 105.00::numeric, current_setting('test.p1')::uuid, current_setting('test.today')::date, 'REF-1'::text),
           ('Payout Partner Two'::text, 1, 105.00::numeric, null::uuid, null::date, null::text)$$,
  'the partner list shows who was paid and who was not');
select throws_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date, 'REF-2')$$,
  'P0001', 'already_paid', 'the same month cannot be paid twice');

-- 20-23. Checked in the table. Not even the database owner can rewrite it.
reset role;
select results_eq(
  $$select amount, status, recorded_by from public.payouts where id = current_setting('test.p1')::uuid$$,
  $$values (105.00::numeric, 'paid'::text, 'b7000000-0000-0000-0000-00000000000a'::uuid)$$,
  'the amount is copied from the settlement, with who recorded it');
select throws_ok(
  $$insert into public.payouts (settlement_id, amount, reference, paid_on)
    values (current_setting('test.s1')::uuid, 105, 'REF-3', current_date)$$,
  '23505', null, 'the database itself refuses a second live payout');
select throws_ok(
  $$update public.payouts set reference = 'CHANGED' where id = current_setting('test.p1')::uuid$$,
  'P0001', 'payout_locked', 'a payout cannot be edited');
select throws_ok(
  $$delete from public.payouts where id = current_setting('test.p1')::uuid$$,
  'P0001', 'payout_locked', 'a payout cannot be deleted');

-- 24-25. Each owner sees only their own payout.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b7000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select results_eq(
  $$select branch_name, amount, paid_on, payout_reference from public.owner_statements()$$,
  $$values ('P1'::text, 105.00::numeric, current_setting('test.today')::date, 'REF-1'::text)$$,
  'an owner sees the date and reference of their payout');
select set_config('request.jwt.claims', '{"sub":"b7000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select results_eq(
  $$select branch_name, amount, paid_on, payout_reference from public.owner_statements()$$,
  $$values ('P2'::text, 105.00::numeric, null::date, null::text)$$,
  'another owner sees their own month as unpaid, and not the first payout');

-- 26-29. Cancelling needs a reason and works once.
select set_config('request.jwt.claims', '{"sub":"b7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$select public.admin_cancel_payout(current_setting('test.p1')::uuid, ' ')$$,
  'P0001', 'reason_required', 'cancelling needs a reason');
select throws_ok($$select public.admin_cancel_payout(gen_random_uuid(), 'Wrong gym')$$,
  'P0001', 'not_found', 'an unknown payout cannot be cancelled');
select lives_ok($$select public.admin_cancel_payout(current_setting('test.p1')::uuid, ' Wrong reference ')$$,
  'an administrator cancels a payout');
select throws_ok($$select public.admin_cancel_payout(current_setting('test.p1')::uuid, 'Again')$$,
  'P0001', 'already_cancelled', 'a payout is cancelled once');

-- 30. The owner no longer sees it as paid.
select set_config('request.jwt.claims', '{"sub":"b7000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select results_eq(
  $$select paid_on, payout_reference from public.owner_statements()$$,
  $$values (null::date, null::text)$$,
  'a cancelled payout is not shown to the owner');

-- 31-32. It can be recorded again, and the list shows one row per gym.
select set_config('request.jwt.claims', '{"sub":"b7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select lives_ok(
  $$select public.admin_record_payout(current_setting('test.s1')::uuid, current_setting('test.today')::date, 'REF-4')$$,
  'the payout is recorded again after cancelling');
select results_eq(
  $$select legal_name, payout_reference from public.admin_settlement_partners(current_setting('test.run')::uuid)$$,
  $$values ('Payout Partner One'::text, 'REF-4'::text), ('Payout Partner Two'::text, null::text)$$,
  'the new payout replaces the cancelled one in the list');

-- 33-34. The cancelled record stays, and every step is logged.
reset role;
select results_eq(
  $$select reference, status, cancel_reason, cancelled_by, cancelled_at is not null
      from public.payouts where id = current_setting('test.p1')::uuid$$,
  $$values ('REF-1'::text, 'cancelled'::text, 'Wrong reference'::text,
            'b7000000-0000-0000-0000-00000000000a'::uuid, true)$$,
  'the cancelled payout stays with its reason');
select results_eq(
  $$select action from public.audit_log
      where entity = 'payouts' and entity_id = current_setting('test.p1')::uuid order by id$$,
  $$values ('INSERT'::text), ('UPDATE'::text)$$,
  'recording and cancelling are logged');

select * from finish();

rollback;
