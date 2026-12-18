-- Check-in rules: access tokens, staff verification, access control and audit.
-- Uses made-up rows only. Everything runs in a transaction and is rolled back.

begin;

select plan(24);

-- M: active subscription. N: none. E: expired period. S: staff at the test gym.
insert into auth.users (id, email) values
  ('d0000000-0000-0000-0000-00000000000a', 'checkin-m@example.test'),
  ('d0000000-0000-0000-0000-00000000000b', 'checkin-n@example.test'),
  ('d0000000-0000-0000-0000-00000000000e', 'checkin-e@example.test'),
  ('d0000000-0000-0000-0000-0000000000f0', 'checkin-s@example.test');

update public.members set full_name = 'Member M'
  where id = 'd0000000-0000-0000-0000-00000000000a';

insert into public.partners (id, legal_name, status) values
  ('d1000000-0000-0000-0000-000000000001', 'Check-in Test Partner', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('d2000000-0000-0000-0000-000000000001', 'd1000000-0000-0000-0000-000000000001', 'Test Gym', 'Dubai', 'Test street', 'approved');
insert into public.gym_staff (user_id, gym_location_id) values
  ('d0000000-0000-0000-0000-0000000000f0', 'd2000000-0000-0000-0000-000000000001');

insert into public.subscriptions (member_id, status, period_start, period_end) values
  ('d0000000-0000-0000-0000-00000000000a', 'active', now() - interval '1 day', now() + interval '30 days'),
  ('d0000000-0000-0000-0000-00000000000e', 'active', now() - interval '60 days', now() - interval '30 days');

-- 1, 2. Signed-out users can call neither function.
-- Members made directly here did not go through sign-up, so they agree to
-- the current consent wording, as every real member has.
update public.members set consent_version = 'draft-1', consented_at = now()
  where consent_version is null and deleted_at is null;

set local role anon;
select throws_ok(
  $$select * from public.issue_access_token()$$,
  '42501', null, 'anon cannot issue a token');
select throws_ok(
  $$select * from public.redeem_access_token('AAAAAAAA', 'd2000000-0000-0000-0000-000000000001', 'short_code')$$,
  '42501', null, 'anon cannot redeem a token');
reset role;

set local role authenticated;

-- 3, 4. No active subscription means no token.
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
select throws_ok(
  $$select * from public.issue_access_token()$$,
  'P0001', 'no_active_subscription', 'a member without a subscription gets no token');
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000e","role":"authenticated"}', true);
select throws_ok(
  $$select * from public.issue_access_token()$$,
  'P0001', 'no_active_subscription', 'a member whose period ended gets no token');

-- 5. A subscribed member gets an 8 character code without look-alike characters.
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select set_config('test.code', (select code from public.issue_access_token()), true);
select matches(
  current_setting('test.code'),
  '^[A-HJKMNP-Z2-9]{8}$',
  'the code has 8 unambiguous characters');

-- 6. Only the hash is stored.
reset role;
select is(
  (select count(*)::int from public.access_tokens
    where token_hash = encode(sha256(convert_to(current_setting('test.code'), 'utf8')), 'hex')),
  1,
  'the token is stored as a hash');
set local role authenticated;

-- 7, 8, 9. Members cannot read tokens, fake a check-in or change a subscription.
select throws_ok(
  $$select * from public.access_tokens$$,
  '42501', null, 'a member cannot read tokens');
select throws_ok(
  $$insert into public.check_ins (member_id, gym_location_id, verification_method, verified_by, token_id)
    values ('d0000000-0000-0000-0000-00000000000a', 'd2000000-0000-0000-0000-000000000001',
            'short_code', 'd0000000-0000-0000-0000-00000000000a', gen_random_uuid())$$,
  '42501', null, 'a member cannot record a check-in directly');
select throws_ok(
  $$update public.subscriptions set period_end = now() + interval '10 years'$$,
  '42501', null, 'a member cannot change a subscription');

-- 10. A member cannot admit themselves.
select is(
  (select result from public.redeem_access_token(current_setting('test.code'), 'd2000000-0000-0000-0000-000000000001', 'short_code')),
  'not_staff',
  'only staff of the gym can redeem');

-- 11, 12, 13. Staff: wrong code, right code typed loosely, then the same code again.
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select is(
  (select result from public.redeem_access_token('ZZZZZZZZ', 'd2000000-0000-0000-0000-000000000001', 'short_code')),
  'invalid_code',
  'an unknown code is refused');
select is(
  (select result || ':' || member_name from public.redeem_access_token(
    ' ' || lower(left(current_setting('test.code'), 4)) || '-' || lower(right(current_setting('test.code'), 4)) || ' ',
    'd2000000-0000-0000-0000-000000000001', 'short_code')),
  'admitted:Member M',
  'staff can admit with the code, ignoring case, spaces and dashes');
select is(
  (select result from public.redeem_access_token(current_setting('test.code'), 'd2000000-0000-0000-0000-000000000001', 'short_code')),
  'already_used',
  'a code works only once');

-- 14. The visit is recorded with who verified it.
reset role;
select is(
  (select count(*)::int from public.check_ins
    where member_id = 'd0000000-0000-0000-0000-00000000000a'
      and verification_method = 'short_code'
      and verified_by = 'd0000000-0000-0000-0000-0000000000f0'),
  1,
  'one check-in is recorded');
set local role authenticated;

-- 15. A new code cancels the previous one.
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select set_config('test.old', (select code from public.issue_access_token()), true);
select set_config('test.new', (select code from public.issue_access_token()), true);
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select is(
  (select result from public.redeem_access_token(current_setting('test.old'), 'd2000000-0000-0000-0000-000000000001', 'qr')),
  'expired',
  'an older code stops working when a new one is issued');

-- 16. A subscription that lapses after issue is refused at the door.
reset role;
update public.subscriptions set status = 'lapsed'
  where member_id = 'd0000000-0000-0000-0000-00000000000a';
set local role authenticated;
select is(
  (select result from public.redeem_access_token(current_setting('test.new'), 'd2000000-0000-0000-0000-000000000001', 'qr')),
  'no_active_subscription',
  'a lapsed subscription is refused');
reset role;
update public.subscriptions set status = 'active'
  where member_id = 'd0000000-0000-0000-0000-00000000000a';

-- 17. A suspended gym cannot admit.
update public.gym_locations set status = 'suspended'
  where id = 'd2000000-0000-0000-0000-000000000001';
set local role authenticated;
select is(
  (select result from public.redeem_access_token(current_setting('test.new'), 'd2000000-0000-0000-0000-000000000001', 'qr')),
  'location_unavailable',
  'a suspended location cannot admit');
reset role;
update public.gym_locations set status = 'approved'
  where id = 'd2000000-0000-0000-0000-000000000001';

-- 18. Five wrong attempts in a minute block even a good code.
delete from public.redeem_attempts;
set local role authenticated;
select count(*) from generate_series(1, 5) as g,
  lateral public.redeem_access_token('WRONG' || g, 'd2000000-0000-0000-0000-000000000001', 'short_code');
select is(
  (select result from public.redeem_access_token(current_setting('test.new'), 'd2000000-0000-0000-0000-000000000001', 'qr')),
  'too_many_attempts',
  'repeated wrong codes block the staff account for a while');

-- Staff who also subscribe cannot admit themselves: visits drive partner payouts.
reset role;
delete from public.redeem_attempts;
insert into public.subscriptions (member_id, status, period_start, period_end) values
  ('d0000000-0000-0000-0000-0000000000f0', 'active', now() - interval '1 day', now() + interval '30 days');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select set_config('test.own', (select code from public.issue_access_token()), true);
select is(
  (select result from public.redeem_access_token(current_setting('test.own'), 'd2000000-0000-0000-0000-000000000001', 'short_code')),
  'own_code',
  'staff cannot admit themselves');

-- 19, 20. Members see only their own visits.
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select is((select count(id)::int from public.check_ins), 1, 'a member sees their own check-in');
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
select is((select count(id)::int from public.check_ins), 0, 'a member sees no one else''s check-ins');
reset role;

-- 21, 22. Subscription and partner changes are audited.
select ok(
  exists (select 1 from public.audit_log where entity = 'subscriptions' and action = 'UPDATE'
            and before->>'status' = 'active' and after->>'status' = 'lapsed'),
  'a subscription status change is audited');
select ok(
  exists (select 1 from public.audit_log where entity = 'partners' and action = 'INSERT'
            and entity_id = 'd1000000-0000-0000-0000-000000000001'),
  'a partner change is audited');

-- 23. The audit log is append-only, even for the service role.
select ok(
  not has_table_privilege('service_role', 'public.audit_log', 'update')
  and not has_table_privilege('service_role', 'public.audit_log', 'delete'),
  'the service role cannot edit the audit log');

select * from finish();

rollback;
