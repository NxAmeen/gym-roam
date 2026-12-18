-- Plan visit limits: every admitted visit in the current membership period
-- counts. With none left, no code is issued, the desk refuses, and an offline
-- save is flagged and not counted. Unlimited plans are never limited.
-- Uses made-up rows only. Everything is rolled back.

begin;

select plan(14);

-- M: member on a 2-visit plan. U: member on an unlimited plan. S: desk staff.
insert into auth.users (id, email) values
  ('e9000000-0000-0000-0000-00000000000a', 'limit-m@example.test'),
  ('e9000000-0000-0000-0000-00000000000b', 'limit-u@example.test'),
  ('e9000000-0000-0000-0000-0000000000f0', 'limit-s@example.test');

insert into public.plans (id, name, price, visit_limit) values
  ('e9200000-0000-0000-0000-000000000002', 'Two Visits Test Plan', 100, 2),
  ('e9200000-0000-0000-0000-000000000009', 'Unlimited Test Plan', 300, null);
insert into public.partners (id, legal_name, status) values
  ('e9300000-0000-0000-0000-000000000001', 'Limit Test Partner', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('e9400000-0000-0000-0000-000000000001', 'e9300000-0000-0000-0000-000000000001',
   'Limit Test Branch', 'Fujairah', '1 Test Street', 'approved');
insert into public.gym_staff (user_id, gym_location_id) values
  ('e9000000-0000-0000-0000-0000000000f0', 'e9400000-0000-0000-0000-000000000001');

-- M: last period (used up) and this period. U: this period, unlimited.
insert into public.subscriptions (id, member_id, plan_id, status, period_start, period_end) values
  ('e9500000-0000-0000-0000-000000000001', 'e9000000-0000-0000-0000-00000000000a',
   'e9200000-0000-0000-0000-000000000002', 'active', now() - interval '40 days', now() - interval '10 days'),
  ('e9500000-0000-0000-0000-000000000002', 'e9000000-0000-0000-0000-00000000000a',
   'e9200000-0000-0000-0000-000000000002', 'active', now() - interval '10 days', now() + interval '20 days'),
  ('e9500000-0000-0000-0000-000000000003', 'e9000000-0000-0000-0000-00000000000b',
   'e9200000-0000-0000-0000-000000000009', 'active', now() - interval '10 days', now() + interval '20 days');

-- Two visits in M's last period, three in U's current one.
insert into public.check_ins (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id)
select member, 'e9400000-0000-0000-0000-000000000001', at, 'qr', 'e9000000-0000-0000-0000-0000000000f0', gen_random_uuid()
from (values
  ('e9000000-0000-0000-0000-00000000000a'::uuid, now() - interval '20 days'),
  ('e9000000-0000-0000-0000-00000000000a'::uuid, now() - interval '19 days'),
  ('e9000000-0000-0000-0000-00000000000b'::uuid, now() - interval '3 days'),
  ('e9000000-0000-0000-0000-00000000000b'::uuid, now() - interval '2 days'),
  ('e9000000-0000-0000-0000-00000000000b'::uuid, now() - interval '1 day')) as v(member, at);

-- A code M showed an hour ago at a desk with no connection.
insert into public.access_tokens (member_id, token_hash, issued_at, expires_at) values
  ('e9000000-0000-0000-0000-00000000000a', encode(sha256(convert_to('LIMITOF1', 'utf8')), 'hex'),
   now() - interval '1 hour', now() - interval '1 hour' + interval '60 seconds');

-- Members made directly here did not go through sign-up, so they agree to
-- the current consent wording, as every real member has.
update public.members set consent_version = 'draft-1', consented_at = now()
  where consent_version is null and deleted_at is null;

set local role authenticated;

-- 1. Last period's visits do not count.
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select results_eq($$select visit_limit, visits_used from public.my_membership()$$,
  $$values (2, 0)$$, 'a new period starts with its full allowance');

-- 2-3. Two visits are admitted.
select set_config('test.code', (select code from public.issue_access_token()), true);
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select is((select result from public.redeem_access_token(current_setting('test.code'), 'e9400000-0000-0000-0000-000000000001', 'qr')),
  'admitted', 'the first visit is admitted');
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select set_config('test.code', (select code from public.issue_access_token()), true);
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select is((select result from public.redeem_access_token(current_setting('test.code'), 'e9400000-0000-0000-0000-000000000001', 'short_code')),
  'admitted', 'the second visit is admitted');

-- 4-5. None left: the member sees it, and no code is issued.
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select results_eq($$select visit_limit, visits_used from public.my_membership()$$,
  $$values (2, 2)$$, 'the member sees both visits used');
select throws_ok($$select * from public.issue_access_token()$$,
  'P0001', 'visit_limit_reached', 'no code is issued once the visits are used');

-- 6-7. A code issued earlier is refused at the desk, and stays unused.
reset role;
insert into public.access_tokens (id, member_id, token_hash, issued_at, expires_at) values
  ('e9600000-0000-0000-0000-000000000001', 'e9000000-0000-0000-0000-00000000000a',
   encode(sha256(convert_to('LIMITON1', 'utf8')), 'hex'), now(), now() + interval '60 seconds');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select is((select result from public.redeem_access_token('LIMITON1', 'e9400000-0000-0000-0000-000000000001', 'qr')),
  'visit_limit_reached', 'the desk refuses a third visit');
reset role;
select is((select used_at from public.access_tokens where id = 'e9600000-0000-0000-0000-000000000001'),
  null, 'the refused code is not used up');

-- 8-10. An offline save over the limit is flagged and not counted.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select is(public.redeem_offline_code('e9700000-0000-0000-0000-000000000001', 'LIMITOF1',
    'e9400000-0000-0000-0000-000000000001', 'qr', now() - interval '1 hour', now()),
  'visit_limit_reached', 'an offline save over the limit is refused');
reset role;
select is((select reason from public.offline_rejections where offline_id = 'e9700000-0000-0000-0000-000000000001'),
  'visit_limit_reached', 'it is flagged for administrators');
select is((select count(*)::int from public.check_ins
            where member_id = 'e9000000-0000-0000-0000-00000000000a'
              and checked_in_at >= now() - interval '10 days'),
  2, 'it is not counted as a visit');

-- 11-13. Unlimited plans are never limited.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
select results_eq($$select visit_limit, visits_used from public.my_membership()$$,
  $$values (null::int, 3)$$, 'an unlimited plan shows no limit');
select set_config('test.code', (select code from public.issue_access_token()), true);
select isnt(current_setting('test.code'), '', 'an unlimited member still gets a code');
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select is((select result from public.redeem_access_token(current_setting('test.code'), 'e9400000-0000-0000-0000-000000000001', 'qr')),
  'admitted', 'an unlimited member is admitted');

-- 14. Without a membership the old answer stays.
select throws_ok($$select * from public.issue_access_token()$$,
  'P0001', 'no_active_subscription', 'without a membership the answer is unchanged');

select * from finish();

rollback;
