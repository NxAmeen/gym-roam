-- Admin billing view: administrators read the stop list for erased accounts
-- and the latest Stripe events. View only. Uses made-up rows only. Everything
-- runs in a transaction and is rolled back.

begin;

select plan(16);

-- M: member. A: administrator.
insert into auth.users (id, email) values
  ('fb000000-0000-0000-0000-00000000000a', 'billview-m@example.test'),
  ('fb000000-0000-0000-0000-0000000000ad', 'billview-a@example.test');
insert into public.admins (id) values ('fb000000-0000-0000-0000-0000000000ad');

-- Two waiting, two finished recently, one finished long ago.
insert into public.billing_stops (stripe_subscription_id, queued_at, stopped_at, attempts, last_error) values
  ('sub_view_w1', now() - interval '3 hours', null, 4, 'rate_limit'),
  ('sub_view_w2', now() - interval '10 minutes', null, 0, null),
  ('sub_view_f1', now() - interval '2 days', now() - interval '1 day', 1, null),
  ('sub_view_f2', now() - interval '6 days', now() - interval '5 days', 2, null),
  ('sub_view_old', now() - interval '41 days', now() - interval '40 days', 1, null);

insert into public.payment_events (id, type, received_at)
select 'evt_view_' || n, 'invoice.paid', now() - make_interval(mins => n)
from generate_series(1, 105) as n;
insert into public.payment_events (id, type, received_at) values
  ('evt_view_new', 'customer.subscription.updated', now() + interval '1 minute');

-- 1, 2. The functions exist.
select has_function('public', 'admin_list_billing_stops', 'the stop list view exists');
select has_function('public', 'admin_list_payment_events', 'the payment events view exists');

-- 3, 4. Signed-out users cannot call them.
set local role anon;
select throws_ok($$select * from public.admin_list_billing_stops()$$,
  '42501', null, 'anon cannot list the stop list');
select throws_ok($$select * from public.admin_list_payment_events()$$,
  '42501', null, 'anon cannot list payment events');
reset role;

set local role authenticated;

-- 5, 6. Members cannot call them.
select set_config('request.jwt.claims', '{"sub":"fb000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$select * from public.admin_list_billing_stops()$$,
  '42501', 'not_admin', 'members cannot list the stop list');
select throws_ok($$select * from public.admin_list_payment_events()$$,
  '42501', 'not_admin', 'members cannot list payment events');

-- 7, 8. Administrators need the second sign-in step.
select set_config('request.jwt.claims', '{"sub":"fb000000-0000-0000-0000-0000000000ad","role":"authenticated","aal":"aal1"}', true);
select throws_ok($$select * from public.admin_list_billing_stops()$$,
  '42501', 'second_step_required', 'administrators need two-step sign-in to list the stop list');
select throws_ok($$select * from public.admin_list_payment_events()$$,
  '42501', 'second_step_required', 'administrators need two-step sign-in to list payment events');

select set_config('request.jwt.claims', '{"sub":"fb000000-0000-0000-0000-0000000000ad","role":"authenticated","aal":"aal2"}', true);

-- 9, 10. Only these columns come back. No member, no email, no amounts.
select is(pg_get_function_result('public.admin_list_billing_stops()'::regprocedure),
  'TABLE(stripe_subscription_id text, queued_at timestamp with time zone, stopped_at timestamp with time zone, attempts integer, last_error text)',
  'the stop list view returns only the subscription id, times, attempts and error');
select is(pg_get_function_result('public.admin_list_payment_events()'::regprocedure),
  'TABLE(id text, type text, received_at timestamp with time zone)',
  'the payment events view returns only the event id, type and time');

-- 11. Waiting first, oldest first; then finished, newest first.
select is(
  (select array_agg(s.stripe_subscription_id order by s.n)
     from public.admin_list_billing_stops() with ordinality as s(stripe_subscription_id, queued_at, stopped_at, attempts, last_error, n)
     where s.stripe_subscription_id like 'sub_view_%'),
  array['sub_view_w1', 'sub_view_w2', 'sub_view_f1', 'sub_view_f2'],
  'waiting entries come first, oldest first, then finished ones, newest first');

-- 12. Entries finished more than 30 days ago are left out.
select is(
  (select count(*)::int from public.admin_list_billing_stops() where stripe_subscription_id = 'sub_view_old'),
  0,
  'entries finished more than 30 days ago are left out');

-- 13. A waiting entry shows its attempts and last error.
select is(
  (select attempts || ':' || last_error from public.admin_list_billing_stops() where stripe_subscription_id = 'sub_view_w1'),
  '4:rate_limit',
  'a waiting entry shows its attempts and last error');

-- 14. Payment events come newest first.
select is(
  (select id from public.admin_list_payment_events() limit 1),
  'evt_view_new',
  'payment events come newest first');

-- 15. At most 100 payment events.
select is(
  (select count(*)::int from public.admin_list_payment_events()),
  100,
  'at most 100 payment events are listed');

-- 16. An event shows its type.
select is(
  (select type from public.admin_list_payment_events() where id = 'evt_view_new'),
  'customer.subscription.updated',
  'a payment event shows its type');

reset role;

select * from finish();
rollback;
