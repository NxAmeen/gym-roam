-- The audit log never keeps Stripe ids. Changes are still logged, but a
-- Stripe customer, subscription or invoice id is left out of the copy, so it
-- cannot outlive an erased account (ADR-010). Uses made-up rows only.
-- Everything is rolled back.

begin;

select plan(9);

insert into auth.users (id, email) values
  ('ac000000-0000-0000-0000-00000000000a', 'audit-stripe-a@example.test');
insert into public.plans (id, name, price, stripe_price_id) values
  ('ac200000-0000-0000-0000-000000000001', 'Audit Test Plan', 300, 'price_audit_test');

insert into public.member_billing
  (member_id, stripe_customer_id, stripe_subscription_id, status, cancel_at_period_end)
values
  ('ac000000-0000-0000-0000-00000000000a', 'cus_audit_a', 'sub_audit_a', 'active', false);
update public.member_billing set status = 'past_due', stripe_subscription_id = 'sub_audit_a2'
  where member_id = 'ac000000-0000-0000-0000-00000000000a';

insert into public.subscriptions
  (id, member_id, plan_id, status, period_start, period_end, amount_aed, stripe_invoice_id)
values
  ('ac500000-0000-0000-0000-000000000001', 'ac000000-0000-0000-0000-00000000000a',
   'ac200000-0000-0000-0000-000000000001', 'active', '2026-01-01 00:00+04', '2026-02-01 00:00+04',
   300, 'in_audit_a');

-- 1-2. Billing changes are still logged, with what changed.
select is(
  (select count(*)::int from public.audit_log
    where entity = 'member_billing'
      and coalesce(after, before) ->> 'member_id' = 'ac000000-0000-0000-0000-00000000000a'),
  2, 'adding and changing billing are both logged');
select is(
  (select after ->> 'status' from public.audit_log
    where entity = 'member_billing' and action = 'UPDATE'
      and after ->> 'member_id' = 'ac000000-0000-0000-0000-00000000000a'),
  'past_due', 'the new status is kept in the log');

-- 3. A membership period's copy keeps its dates and amount.
select is(
  (select (after ->> 'amount_aed')::numeric from public.audit_log
    where entity = 'subscriptions' and entity_id = 'ac500000-0000-0000-0000-000000000001'),
  300::numeric, 'the period''s amount is kept in the log');

-- 4. The period itself keeps its invoice id, for reproducible payouts.
select is(
  (select stripe_invoice_id from public.subscriptions where id = 'ac500000-0000-0000-0000-000000000001'),
  'in_audit_a', 'the period keeps its invoice id');

-- Erase the account: renewal was on, so a stop is queued.
delete from auth.users where id = 'ac000000-0000-0000-0000-00000000000a';

-- 5. The billing row's deletion is logged too.
select is(
  (select count(*)::int from public.audit_log
    where entity = 'member_billing' and action = 'DELETE'
      and before ->> 'member_id' = 'ac000000-0000-0000-0000-00000000000a'),
  1, 'erasing the billing row is logged');

-- 6. The stop list keeps the subscription until Stripe confirms.
select is(
  (select count(*)::int from public.billing_stops where stripe_subscription_id = 'sub_audit_a2'),
  1, 'the stop list keeps the subscription id it needs');

-- 7-9. No audit row holds any of the Stripe ids.
select is(
  (select count(*)::int from public.audit_log
    where coalesce(before::text, '') || coalesce(after::text, '') ~ '(cus|sub)_audit_a'),
  0, 'no audit row keeps the customer or subscription id');
select is(
  (select count(*)::int from public.audit_log
    where coalesce(before::text, '') || coalesce(after::text, '') like '%in_audit_a%'),
  0, 'no audit row keeps the invoice id');
select is(
  (select count(*)::int from public.audit_log
    where before ? 'stripe_customer_id' or after ? 'stripe_customer_id'
       or before ? 'stripe_subscription_id' or after ? 'stripe_subscription_id'
       or before ? 'stripe_invoice_id' or after ? 'stripe_invoice_id'),
  0, 'no audit row in the database has a Stripe id field');

select * from finish();

rollback;
