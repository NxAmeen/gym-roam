-- Stopping renewal when an account is erased (ADR-010, ADR-004). Erasing a
-- member deletes their Stripe ids, so the subscription id is first saved on a
-- private stop list. A server function then cancels it at Stripe. The list holds
-- no member id and no personal data. Uses made-up rows only. Everything is
-- rolled back.

begin;

select plan(29);

-- A: renewal still on. B: renewal already set to end. C: no billing at all.
-- D: already cancelled. E: a Stripe customer but no subscription yet.
insert into auth.users (id, email) values
  ('fa000000-0000-0000-0000-00000000000a', 'stop-a@example.test'),
  ('fa000000-0000-0000-0000-00000000000b', 'stop-b@example.test'),
  ('fa000000-0000-0000-0000-00000000000c', 'stop-c@example.test'),
  ('fa000000-0000-0000-0000-00000000000d', 'stop-d@example.test'),
  ('fa000000-0000-0000-0000-00000000000e', 'stop-e@example.test');

insert into public.member_billing
  (member_id, stripe_customer_id, stripe_subscription_id, status, cancel_at_period_end)
values
  ('fa000000-0000-0000-0000-00000000000a', 'cus_stop_a', 'sub_stop_a', 'active', false),
  ('fa000000-0000-0000-0000-00000000000b', 'cus_stop_b', 'sub_stop_b', 'active', true),
  ('fa000000-0000-0000-0000-00000000000d', 'cus_stop_d', 'sub_stop_d', 'canceled', false),
  ('fa000000-0000-0000-0000-00000000000e', 'cus_stop_e', null, 'incomplete', false);

-- 1-6. The list is closed to clients and holds no member.
select has_table('public', 'billing_stops', 'the stop list exists');
select hasnt_column('public', 'billing_stops', 'member_id',
  'the stop list does not say who the member was');
select ok((select relrowsecurity from pg_class where oid = 'public.billing_stops'::regclass),
  'row-level security is on for the stop list');
select ok(not has_any_column_privilege('authenticated', 'public.billing_stops', 'select'),
  'a signed-in person cannot read the stop list');
select ok(not has_any_column_privilege('anon', 'public.billing_stops', 'select'),
  'anon cannot read the stop list');
select ok(not has_any_column_privilege('authenticated', 'public.billing_stops', 'insert'),
  'a signed-in person cannot add to the stop list');

-- 7-11. Only the service role may work the list.
select ok(not has_function_privilege('authenticated', 'public.billing_next_stops(integer)', 'execute'),
  'a signed-in person cannot read what is waiting to stop');
select ok(not has_function_privilege('anon', 'public.billing_next_stops(integer)', 'execute'),
  'anon cannot read what is waiting to stop');
select ok(not has_function_privilege('authenticated', 'public.billing_mark_stop(uuid, text)', 'execute'),
  'a signed-in person cannot mark a stop done');
select ok(has_function_privilege('service_role', 'public.billing_next_stops(integer)', 'execute'),
  'the server can read what is waiting to stop');
select ok(has_function_privilege('service_role', 'public.billing_mark_stop(uuid, text)', 'execute'),
  'the server can mark a stop done');

-- Erase all five accounts, as the daily job or an administrator would.
delete from auth.users where id in (
  'fa000000-0000-0000-0000-00000000000a', 'fa000000-0000-0000-0000-00000000000b',
  'fa000000-0000-0000-0000-00000000000c', 'fa000000-0000-0000-0000-00000000000d',
  'fa000000-0000-0000-0000-00000000000e');

-- 12-15. Only a renewal that is still on is queued.
select is((select count(*) from public.billing_stops), 1::bigint,
  'only the account with renewal still on is queued');
select is((select stripe_subscription_id from public.billing_stops), 'sub_stop_a',
  'the queued id is the active subscription');
select is((select count(*) from public.member_billing
  where member_id::text like 'fa000000-%'), 0::bigint,
  'the billing rows are still erased');
select ok((select stopped_at is null and attempts = 0 and last_error is null
  from public.billing_stops), 'a new entry is waiting, with no attempts');

-- 16. The queue is audited.
select ok(exists (select 1 from public.audit_log
  where entity = 'billing_stops' and action = 'INSERT'),
  'queueing a stop is written to the audit log');

set local role service_role;

-- 17-18. The server sees the waiting entry.
select is((select count(*) from public.billing_next_stops(10)), 1::bigint,
  'the server sees one entry waiting');
select is((select stripe_subscription_id from public.billing_next_stops(10)), 'sub_stop_a',
  'the entry carries the subscription id to cancel');

-- 19-22. A failed attempt keeps the entry for another try.
select lives_ok(
  $$select public.billing_mark_stop((select id from public.billing_next_stops(10)), 'stripe_unreachable')$$,
  'the server records a failed attempt');
select is((select count(*) from public.billing_next_stops(10)), 1::bigint,
  'a failed entry is still waiting');
select is((select attempts from public.billing_stops), 1,
  'the failed attempt is counted');
select is((select last_error from public.billing_stops), 'stripe_unreachable',
  'the reason is kept');

-- 23-25. A success finishes it, and doing it again changes nothing.
select lives_ok(
  $$select public.billing_mark_stop((select id from public.billing_stops), null)$$,
  'the server marks the stop done');
select is((select count(*) from public.billing_next_stops(10)), 0::bigint,
  'a finished entry no longer waits');
select lives_ok(
  $$select public.billing_mark_stop((select id from public.billing_stops), null)$$,
  'marking it done again is harmless');

-- 26-27. The limit is respected and a long error is cut short.
reset role;
insert into public.billing_stops (stripe_subscription_id)
  select 'sub_stop_bulk_' || g from generate_series(1, 5) g;
set local role service_role;
select is((select count(*) from public.billing_next_stops(3)), 3::bigint,
  'the server gets no more than the limit it asked for');
select lives_ok(
  $$select public.billing_mark_stop((select id from public.billing_next_stops(1)), repeat('x', 500))$$,
  'a very long error is accepted');

-- 28-29. The hourly caller is closed to clients, and with nothing set up in
-- the vault it quietly does nothing.
reset role;
select ok(not has_function_privilege('authenticated', 'private.call_stop_function()', 'execute'),
  'a signed-in person cannot trigger the hourly call');
select lives_ok($$select private.call_stop_function()$$,
  'the hourly call does nothing, without error, when the vault is not set up');

select * from finish();
rollback;
