-- Plans, and the server's answer to "am I a member right now?".
-- Uses made-up rows only. Everything runs in a transaction and is rolled back.

begin;

select plan(18);

-- A: active. B: none. E: expired. L: lapsed. N: active, no plan. R: retired plan. T: two periods.
insert into auth.users (id, email) values
  ('f0000000-0000-0000-0000-00000000000a', 'plan-a@example.test'),
  ('f0000000-0000-0000-0000-00000000000b', 'plan-b@example.test'),
  ('f0000000-0000-0000-0000-00000000000e', 'plan-e@example.test'),
  ('f0000000-0000-0000-0000-0000000000f1', 'plan-l@example.test'),
  ('f0000000-0000-0000-0000-0000000000f2', 'plan-n@example.test'),
  ('f0000000-0000-0000-0000-0000000000f3', 'plan-r@example.test'),
  ('f0000000-0000-0000-0000-0000000000f4', 'plan-t@example.test');

insert into public.plans (id, name, price, is_active) values
  ('f1000000-0000-0000-0000-000000000001', 'Test Monthly', 100, true),
  ('f1000000-0000-0000-0000-000000000002', 'Test Retired', 50, false);

insert into public.subscriptions (member_id, plan_id, status, period_start, period_end) values
  ('f0000000-0000-0000-0000-00000000000a', 'f1000000-0000-0000-0000-000000000001', 'active', now() - interval '1 day', now() + interval '20 days'),
  ('f0000000-0000-0000-0000-00000000000e', 'f1000000-0000-0000-0000-000000000001', 'active', now() - interval '60 days', now() - interval '30 days'),
  ('f0000000-0000-0000-0000-0000000000f1', 'f1000000-0000-0000-0000-000000000001', 'lapsed', now() - interval '1 day', now() + interval '20 days'),
  ('f0000000-0000-0000-0000-0000000000f2', null, 'active', now() - interval '1 day', now() + interval '20 days'),
  ('f0000000-0000-0000-0000-0000000000f3', 'f1000000-0000-0000-0000-000000000002', 'active', now() - interval '1 day', now() + interval '20 days'),
  ('f0000000-0000-0000-0000-0000000000f4', 'f1000000-0000-0000-0000-000000000001', 'active', now() - interval '1 day', now() + interval '5 days'),
  ('f0000000-0000-0000-0000-0000000000f4', 'f1000000-0000-0000-0000-000000000001', 'active', now() - interval '1 day', now() + interval '40 days');

-- 1-2. Signed-out users get neither plans nor a membership answer.
select ok(not has_any_column_privilege('anon', 'public.plans', 'select'),
  'anon cannot read plans');
select ok(not has_function_privilege('anon', 'public.my_membership()', 'execute'),
  'anon cannot ask about a membership');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);

-- 3-4. Members see only plans on sale.
select is(
  (select count(*)::int from public.plans where id = 'f1000000-0000-0000-0000-000000000001'),
  1, 'a member sees a plan on sale');
select is(
  (select count(*)::int from public.plans where id = 'f1000000-0000-0000-0000-000000000002'),
  0, 'a member does not see a retired plan');

-- 5-7. Members cannot change plans.
select throws_ok(
  $$insert into public.plans (name, price) values ('Free', 0)$$,
  '42501', null, 'a member cannot add a plan');
select throws_ok(
  $$update public.plans set price = 0$$,
  '42501', null, 'a member cannot change a price');
select throws_ok(
  $$delete from public.plans$$,
  '42501', null, 'a member cannot delete a plan');

-- 8-9. No subscription, or an ended one, is not a membership.
select is((select is_member from public.my_membership()), false,
  'no subscription means not a member');
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-00000000000e","role":"authenticated"}', true);
select is((select is_member from public.my_membership()), false,
  'an ended period means not a member');

-- 10-12. An active member gets the plan, the end date and the price.
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select results_eq(
  $$select is_member, plan_name from public.my_membership()$$,
  $$values (true, 'Test Monthly'::text)$$,
  'an active member is told so, with the plan name');
select is((select valid_until from public.my_membership()), now() + interval '20 days',
  'the end date is returned');
select results_eq(
  $$select price, currency, billing_interval from public.my_membership()$$,
  $$values (100.00::numeric(10,2), 'AED'::text, 'month'::text)$$,
  'the price is returned');

-- 13-15. Lapsed, no plan, retired plan.
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-0000000000f1","role":"authenticated"}', true);
select is((select is_member from public.my_membership()), false,
  'a lapsed subscription is not a membership');
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-0000000000f2","role":"authenticated"}', true);
select results_eq(
  $$select is_member, plan_name from public.my_membership()$$,
  $$values (true, null::text)$$,
  'a membership without a plan still counts');
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-0000000000f3","role":"authenticated"}', true);
select is((select plan_name from public.my_membership()), 'Test Retired',
  'a subscriber still sees their retired plan');

-- 16. Members can read which plan their own subscription is on.
select is((select plan_id from public.subscriptions), 'f1000000-0000-0000-0000-000000000002'::uuid,
  'a member sees the plan on their own subscription');

-- 17. With two periods, the later end date is shown.
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-0000000000f4","role":"authenticated"}', true);
select is((select valid_until from public.my_membership()), now() + interval '40 days',
  'the latest end date wins');

-- 18. A price change is logged.
reset role;
update public.plans set price = 120 where id = 'f1000000-0000-0000-0000-000000000001';
select is(
  (select (after ->> 'price')::numeric from public.audit_log
     where entity = 'plans' and entity_id = 'f1000000-0000-0000-0000-000000000001' and action = 'UPDATE'),
  120.00, 'a price change is logged');

select * from finish();

rollback;
