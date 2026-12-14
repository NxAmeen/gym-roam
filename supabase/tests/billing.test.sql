-- Billing with Stripe (ADR-004): only the server, using the service role
-- inside Edge Functions, records customers, events and paid periods. A member
-- reads only their own billing status, never Stripe ids. Uses made-up rows
-- only. Everything is rolled back.

begin;

select plan(34);

-- A and C: members. Neither has a membership yet.
insert into auth.users (id, email) values
  ('f8000000-0000-0000-0000-00000000000a', 'bill-a@example.test'),
  ('f8000000-0000-0000-0000-00000000000c', 'bill-c@example.test');
insert into public.plans (id, name, price, stripe_price_id) values
  ('f8100000-0000-0000-0000-000000000001', 'Billing Test Plan', 299, 'price_test_monthly');

-- 1-7. Only the service role may call the server functions.
select ok(not has_function_privilege('authenticated', 'public.billing_claim_event(text, text)', 'execute'),
  'a signed-in person cannot claim a Stripe event');
select ok(not has_function_privilege('authenticated', 'public.billing_customer(uuid)', 'execute'),
  'a signed-in person cannot read a Stripe customer id');
select ok(not has_function_privilege('authenticated', 'public.billing_link(uuid, text, text)', 'execute'),
  'a signed-in person cannot link a Stripe customer');
select ok(not has_function_privilege('authenticated',
  'public.billing_record_paid_period(text, text, text, text, timestamptz, timestamptz, numeric, numeric)', 'execute'),
  'a signed-in person cannot record a paid period');
select ok(not has_function_privilege('authenticated',
  'public.billing_set_status(text, text, text, boolean, timestamptz)', 'execute'),
  'a signed-in person cannot set billing status');
select ok(not has_function_privilege('anon',
  'public.billing_record_paid_period(text, text, text, text, timestamptz, timestamptz, numeric, numeric)', 'execute'),
  'anon cannot record a paid period');
select ok(has_function_privilege('service_role',
  'public.billing_record_paid_period(text, text, text, text, timestamptz, timestamptz, numeric, numeric)', 'execute'),
  'the server can record a paid period');

-- 8-11. The billing tables and Stripe price ids stay closed to clients.
select ok(not has_any_column_privilege('authenticated', 'public.member_billing', 'select'),
  'a signed-in person cannot read member billing directly');
select ok(not has_any_column_privilege('authenticated', 'public.payment_events', 'select'),
  'a signed-in person cannot read payment events');
select ok(not has_column_privilege('authenticated', 'public.plans', 'stripe_price_id', 'select'),
  'a signed-in person cannot read Stripe price ids');
select ok(not has_function_privilege('anon', 'public.my_billing()', 'execute'),
  'anon cannot read billing status');

set local role service_role;

-- 12-13. Each Stripe event is handled once.
select is(public.billing_claim_event('evt_test_1', 'invoice.paid'), true,
  'a new event is claimed');
select is(public.billing_claim_event('evt_test_1', 'invoice.paid'), false,
  'the same event again is reported as seen');

-- 14-17. Linking a member to a Stripe customer.
select is(public.billing_customer('f8000000-0000-0000-0000-00000000000a'), null,
  'a member starts with no Stripe customer');
select lives_ok(
  $$select public.billing_link('f8000000-0000-0000-0000-00000000000a', 'cus_test_a', null)$$,
  'the server links a member to a Stripe customer');
select is(public.billing_customer('f8000000-0000-0000-0000-00000000000a'), 'cus_test_a',
  'the linked customer is found again');
select throws_ok(
  $$select public.billing_link('f8000000-0000-0000-0000-00000000000c', 'cus_test_a', null)$$,
  '23505', null, 'one Stripe customer cannot belong to two members');

-- 18-22. A paid invoice adds one membership period, once.
select lives_ok(
  $$select public.billing_record_paid_period('cus_test_a', 'sub_test_a', 'in_test_1', 'price_test_monthly',
      now() - interval '1 day', now() + interval '29 days', 299, 14.24)$$,
  'a paid invoice is recorded');
select results_eq(
  $$select status, amount_aed, tax_aed, plan_id from public.subscriptions where stripe_invoice_id = 'in_test_1'$$,
  $$values ('active'::text, 299.00::numeric(10,2), 14.24::numeric(10,2), 'f8100000-0000-0000-0000-000000000001'::uuid)$$,
  'the period has the amount and VAT paid and the plan');
select public.billing_record_paid_period('cus_test_a', 'sub_test_a', 'in_test_1', 'price_test_monthly',
  now() - interval '1 day', now() + interval '29 days', 299, 14.24);
select is((select count(*)::int from public.subscriptions where stripe_invoice_id = 'in_test_1'), 1,
  'the same invoice again adds nothing');
select throws_ok(
  $$select public.billing_record_paid_period('cus_unknown', 'sub_x', 'in_test_2', 'price_test_monthly',
      now(), now() + interval '30 days', 299, 0)$$,
  'P0001', 'unknown_customer', 'an unknown customer is refused');
select throws_ok(
  $$select public.billing_record_paid_period('cus_test_a', 'sub_test_a', 'in_test_3', 'price_unknown',
      now(), now() + interval '30 days', 299, 0)$$,
  'P0001', 'unknown_price', 'an unknown price is refused');

-- 23-25. Status from Stripe.
select lives_ok(
  $$select public.billing_set_status('cus_test_a', 'sub_test_a', 'active', true, now() + interval '29 days')$$,
  'the server records the subscription status');
select throws_ok(
  $$select public.billing_set_status('cus_test_a', 'sub_test_a', 'paused_forever', false, null)$$,
  '23514', null, 'an unknown status is refused');
select throws_ok(
  $$select public.billing_set_status('cus_unknown', 'sub_x', 'active', false, null)$$,
  'P0001', 'unknown_customer', 'status for an unknown customer is refused');

-- 26. The new period counts as a membership.
reset role;
select ok(private.has_active_subscription('f8000000-0000-0000-0000-00000000000a'),
  'a paid period makes the member active for check-in');

-- 27-30. Members see only their own status, never Stripe ids.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"f8000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal1"}', true);
select results_eq(
  $$select status, cancel_at_period_end from public.my_billing()$$,
  $$values ('active'::text, true)$$,
  'a member reads their own billing status');
select is((select is_member from public.my_membership()), true,
  'the member is a member');
select is(public.my_data() -> 'billing' ->> 'status', 'active',
  'the data copy includes billing status');
select set_config('request.jwt.claims', '{"sub":"f8000000-0000-0000-0000-00000000000c","role":"authenticated","aal":"aal1"}', true);
select is((select count(*)::int from public.my_billing()), 0,
  'another member sees no billing');

-- 31. Changes are audited.
reset role;
select ok(exists (
  select 1 from public.audit_log where entity = 'member_billing'),
  'billing changes are logged');

-- 32-34. Erasing the account removes the Stripe ids and keeps the period.
delete from auth.users where id = 'f8000000-0000-0000-0000-00000000000a';
select is((select count(*)::int from public.member_billing
             where member_id = 'f8000000-0000-0000-0000-00000000000a'), 0,
  'erasing the account removes the Stripe ids');
select is((select count(*)::int from public.subscriptions where stripe_invoice_id = 'in_test_1'), 1,
  'the paid period is kept for settlements');
set local role service_role;
select throws_ok(
  $$select public.billing_record_paid_period('cus_test_a', 'sub_test_a', 'in_test_4', 'price_test_monthly',
      now(), now() + interval '30 days', 299, 0)$$,
  'P0001', 'unknown_customer', 'a late invoice for an erased account gives no access');

select * from finish();

rollback;
