-- A member with more than one Stripe subscription (ADR-004, ADR-010). The full
-- message flow is tested in supabase/functions/server_tests. Uses made-up rows
-- only. Everything is rolled back.

begin;

select plan(12);

insert into auth.users (id, email) values
  ('fb000000-0000-0000-0000-00000000000a', 'second-a@example.test');

-- 1-2. Only the server can read the extra subscriptions.
select ok(not has_column_privilege('authenticated', 'public.member_billing', 'extra_subscription_ids', 'select'),
  'a signed-in person cannot read extra subscriptions');
select ok(not has_column_privilege('anon', 'public.member_billing', 'extra_subscription_ids', 'select'),
  'anon cannot read extra subscriptions');

set local role service_role;
select public.billing_link('fb000000-0000-0000-0000-00000000000a', 'cus_b1', null);
select public.billing_link('fb000000-0000-0000-0000-00000000000a', 'cus_b2', null);

-- 3. The first customer stays.
select is(public.billing_customer('fb000000-0000-0000-0000-00000000000a'), 'cus_b1',
  'a second customer does not replace the first');

-- 4-5. A new subscription is known before Stripe reports its status.
select public.billing_link('fb000000-0000-0000-0000-00000000000a', 'cus_b1', 'sub_b1');
select results_eq(
  $$select stripe_subscription_id, status from public.member_billing where stripe_customer_id = 'cus_b1'$$,
  $$values ('sub_b1'::text, 'incomplete'::text)$$, 'the subscription is linked');
select public.billing_set_status('cus_b1', 'sub_b1', 'active', false, now() + interval '30 days');
select public.billing_link('fb000000-0000-0000-0000-00000000000a', 'cus_b1', 'sub_old');
select is((select stripe_subscription_id from public.member_billing where stripe_customer_id = 'cus_b1'),
  'sub_b1', 'linking another does not replace a live one');

-- 6-7. A second live one is kept once, however often Stripe says so.
select public.billing_set_status('cus_b1', 'sub_b2', 'active', false, now() + interval '30 days');
select public.billing_set_status('cus_b1', 'sub_b2', 'past_due', false, now() + interval '30 days');
select is((select extra_subscription_ids from public.member_billing where stripe_customer_id = 'cus_b1'),
  array['sub_b2'], 'a second live subscription is kept, once');
select is((select status from public.member_billing where stripe_customer_id = 'cus_b1'),
  'active', 'the member''s own status is unchanged');

-- 8. One that will not be charged again needs no stopping.
select public.billing_set_status('cus_b1', 'sub_b2', 'active', true, now() + interval '30 days');
select is((select extra_subscription_ids from public.member_billing where stripe_customer_id = 'cus_b1'),
  '{}'::text[], 'a second one set to end is dropped');

-- 9. A dead one is never added.
select public.billing_set_status('cus_b1', 'sub_b3', 'incomplete', false, null);
select is((select extra_subscription_ids from public.member_billing where stripe_customer_id = 'cus_b1'),
  '{}'::text[], 'a subscription that is not live is not kept');

-- 10-11. Erasing the account queues every live one.
select public.billing_set_status('cus_b1', 'sub_b2', 'active', false, now() + interval '30 days');
reset role;
delete from auth.users where id = 'fb000000-0000-0000-0000-00000000000a';
select results_eq(
  $$select stripe_subscription_id from public.billing_stops
      where stripe_subscription_id like 'sub\_b_' order by 1$$,
  $$values ('sub_b1'::text), ('sub_b2'::text)$$, 'both subscriptions are queued to stop');
select is((select count(*)::int from public.member_billing where stripe_customer_id = 'cus_b1'), 0,
  'the billing row is erased');

-- 12. The log keeps no trace of the ids.
select is((select count(*)::int from public.audit_log
    where before::text like '%"sub\_b_"%' or after::text like '%"sub\_b_"%'
       or before ? 'extra_subscription_ids' or after ? 'extra_subscription_ids'), 0,
  'the audit log holds none of the subscription ids');

select * from finish();
rollback;
