-- Offline check-in: codes saved at a desk without a connection and sent later.
-- Uses made-up rows only. Everything runs in a transaction and is rolled back.

begin;

select plan(30);

-- M: member. L: member whose period ended. S: staff at gym G. T: staff at gym H.
-- A: administrator. S also subscribes, to test own codes.
insert into auth.users (id, email) values
  ('f0000000-0000-0000-0000-00000000000a', 'offline-m@example.test'),
  ('f0000000-0000-0000-0000-00000000000b', 'offline-l@example.test'),
  ('f0000000-0000-0000-0000-0000000000f0', 'offline-s@example.test'),
  ('f0000000-0000-0000-0000-0000000000f1', 'offline-t@example.test'),
  ('f0000000-0000-0000-0000-0000000000ad', 'offline-a@example.test');

insert into public.admins (id) values ('f0000000-0000-0000-0000-0000000000ad');

insert into public.partners (id, legal_name, status) values
  ('f1000000-0000-0000-0000-000000000001', 'Offline Test Partner', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('f2000000-0000-0000-0000-000000000001', 'f1000000-0000-0000-0000-000000000001', 'Offline Gym G', 'Dubai', 'Test street', 'approved'),
  ('f2000000-0000-0000-0000-000000000002', 'f1000000-0000-0000-0000-000000000001', 'Offline Gym H', 'Dubai', 'Test street', 'approved');
insert into public.gym_staff (user_id, gym_location_id) values
  ('f0000000-0000-0000-0000-0000000000f0', 'f2000000-0000-0000-0000-000000000001'),
  ('f0000000-0000-0000-0000-0000000000f1', 'f2000000-0000-0000-0000-000000000002');

insert into public.subscriptions (member_id, status, period_start, period_end) values
  ('f0000000-0000-0000-0000-00000000000a', 'active', now() - interval '10 days', now() + interval '20 days'),
  ('f0000000-0000-0000-0000-00000000000b', 'active', now() - interval '30 days', now() - interval '1 hour'),
  ('f0000000-0000-0000-0000-0000000000f0', 'active', now() - interval '10 days', now() + interval '20 days');

-- Made-up codes, stored as hashes the way issue_access_token stores them.
-- Each code is valid for 60 seconds starting at the time shown.
insert into public.access_tokens (id, member_id, token_hash, issued_at, expires_at) values
  ('f3000000-0000-0000-0000-000000000001', 'f0000000-0000-0000-0000-00000000000a',
   encode(sha256(convert_to('AAAAAAA2', 'utf8')), 'hex'), now() - interval '2 hours', now() - interval '2 hours' + interval '60 seconds'),
  ('f3000000-0000-0000-0000-000000000002', 'f0000000-0000-0000-0000-00000000000a',
   encode(sha256(convert_to('AAAAAAA3', 'utf8')), 'hex'), now() - interval '3 hours', now() - interval '3 hours' + interval '60 seconds'),
  ('f3000000-0000-0000-0000-000000000003', 'f0000000-0000-0000-0000-00000000000a',
   encode(sha256(convert_to('AAAAAAA4', 'utf8')), 'hex'), now() - interval '4 hours', now() - interval '4 hours' + interval '60 seconds'),
  ('f3000000-0000-0000-0000-000000000004', 'f0000000-0000-0000-0000-00000000000a',
   encode(sha256(convert_to('AAAAAAA5', 'utf8')), 'hex'), now() - interval '30 hours', now() - interval '30 hours' + interval '60 seconds'),
  ('f3000000-0000-0000-0000-000000000005', 'f0000000-0000-0000-0000-00000000000b',
   encode(sha256(convert_to('AAAAAAA6', 'utf8')), 'hex'), now() - interval '5 minutes', now() - interval '5 minutes' + interval '60 seconds'),
  ('f3000000-0000-0000-0000-000000000006', 'f0000000-0000-0000-0000-0000000000f0',
   encode(sha256(convert_to('AAAAAAA7', 'utf8')), 'hex'), now() - interval '5 hours', now() - interval '5 hours' + interval '60 seconds'),
  ('f3000000-0000-0000-0000-000000000007', 'f0000000-0000-0000-0000-00000000000a',
   encode(sha256(convert_to('AAAAAAA8', 'utf8')), 'hex'), now() - interval '6 hours', now() - interval '6 hours' + interval '60 seconds'),
  ('f3000000-0000-0000-0000-000000000008', 'f0000000-0000-0000-0000-00000000000a',
   encode(sha256(convert_to('AAAAAAA9', 'utf8')), 'hex'), now() - interval '7 hours', now() - interval '7 hours' + interval '60 seconds');
-- AAAAAAA4 was already used online.
update public.access_tokens set used_at = now() - interval '4 hours' + interval '10 seconds'
  where id = 'f3000000-0000-0000-0000-000000000003';

-- 1. Signed-out users cannot send saved codes.
set local role anon;
select throws_ok(
  $$select public.redeem_offline_code(gen_random_uuid(), 'AAAAAAA2', 'f2000000-0000-0000-0000-000000000001', 'qr', now(), now())$$,
  '42501', null, 'anon cannot send a saved code');
reset role;

set local role authenticated;

-- 2, 3. Staff of another gym get not_staff, and nothing is stored.
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-0000000000f1","role":"authenticated"}', true);
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-000000000001', 'AAAAAAA2', 'f2000000-0000-0000-0000-000000000001', 'qr',
    now() - interval '2 hours' + interval '10 seconds', now()),
  'not_staff',
  'staff of another gym cannot send codes for this gym');
reset role;
select is(
  (select used_at from public.access_tokens where id = 'f3000000-0000-0000-0000-000000000001'),
  null,
  'a refused sender does not use up the code');
set local role authenticated;

-- 4. A seen time after the sent time is refused.
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select throws_ok(
  $$select public.redeem_offline_code(gen_random_uuid(), 'AAAAAAA2', 'f2000000-0000-0000-0000-000000000001', 'qr', now(), now() - interval '1 minute')$$,
  '22023', 'invalid_time', 'a code cannot be seen after it was sent');

-- 5. A code seen while valid, sent two hours later, is counted.
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-000000000002', 'aaaa-aaa2', 'f2000000-0000-0000-0000-000000000001', 'qr',
    now() - interval '2 hours' + interval '10 seconds', now()),
  'admitted',
  'a code seen while valid is counted when sent later');

-- 6, 7, 8. The visit has the seen time and is marked offline; the code is used up.
reset role;
select ok(
  (select abs(extract(epoch from checked_in_at - (now() - interval '2 hours' + interval '10 seconds'))) < 2
     from public.check_ins where offline_id = 'f4000000-0000-0000-0000-000000000002'),
  'the visit time is when the desk saw the code');
select is(
  (select verified_by::text || ':' || verification_method || ':' || gym_location_id::text
     from public.check_ins where offline_id = 'f4000000-0000-0000-0000-000000000002'),
  'f0000000-0000-0000-0000-0000000000f0:qr:f2000000-0000-0000-0000-000000000001',
  'the visit records who saw it, how and where');
select isnt(
  (select used_at from public.access_tokens where id = 'f3000000-0000-0000-0000-000000000001'),
  null,
  'the code is used up');
set local role authenticated;

-- 9, 10. Sending the same saved code again gives the same answer and no second visit.
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-000000000002', 'AAAAAAA2', 'f2000000-0000-0000-0000-000000000001', 'qr',
    now() - interval '2 hours' + interval '10 seconds', now()),
  'admitted',
  'sending again returns the first answer');
reset role;
select is(
  (select count(*)::int from public.check_ins where token_id = 'f3000000-0000-0000-0000-000000000001'),
  1,
  'sending again does not count a second visit');
set local role authenticated;

-- 11. The same code saved twice counts once; the second save is flagged.
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-000000000003', 'AAAAAAA2', 'f2000000-0000-0000-0000-000000000001', 'qr',
    now() - interval '2 hours' + interval '20 seconds', now()),
  'already_used',
  'a second save of one code is flagged as already used');

-- 12. A desk clock one hour fast still works: only the gap between seen and sent is used.
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-000000000004', 'AAAAAAA3', 'f2000000-0000-0000-0000-000000000001', 'short_code',
    now() - interval '3 hours' + interval '15 seconds' + interval '1 hour', now() + interval '1 hour'),
  'admitted',
  'a wrong desk clock does not matter');

-- 13. A code seen after it expired is flagged.
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-000000000005', 'AAAAAAA8', 'f2000000-0000-0000-0000-000000000001', 'qr',
    now() - interval '6 hours' + interval '5 minutes', now()),
  'expired',
  'a code seen after it expired is flagged');

-- 14. A code already used online is flagged.
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-000000000006', 'AAAAAAA4', 'f2000000-0000-0000-0000-000000000001', 'qr',
    now() - interval '4 hours' + interval '20 seconds', now()),
  'already_used',
  'a code already used online is flagged');

-- 15, 16. A code saved more than 24 hours ago is flagged and not used up.
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-000000000007', 'AAAAAAA5', 'f2000000-0000-0000-0000-000000000001', 'qr',
    now() - interval '30 hours' + interval '10 seconds', now()),
  'too_old',
  'a code saved more than 24 hours ago is flagged');
reset role;
select is(
  (select used_at from public.access_tokens where id = 'f3000000-0000-0000-0000-000000000004'),
  null,
  'a code that was too old is not used up');
set local role authenticated;

-- 17. A membership that had ended when the code was seen is flagged.
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-000000000008', 'AAAAAAA6', 'f2000000-0000-0000-0000-000000000001', 'qr',
    now() - interval '5 minutes' + interval '10 seconds', now()),
  'no_active_subscription',
  'an ended membership is flagged');

-- 18. Staff cannot count their own code.
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-000000000009', 'AAAAAAA7', 'f2000000-0000-0000-0000-000000000001', 'qr',
    now() - interval '5 hours' + interval '10 seconds', now()),
  'own_code',
  'staff cannot count their own code');

-- 19. An unknown code is flagged.
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-00000000000a', 'ZZZZZZZZ', 'f2000000-0000-0000-0000-000000000001', 'short_code',
    now() - interval '1 hour', now()),
  'invalid_code',
  'an unknown code is flagged');

-- 20. Sending a flagged code again gives the same answer and no second flag.
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-00000000000a', 'ZZZZZZZZ', 'f2000000-0000-0000-0000-000000000001', 'short_code',
    now() - interval '1 hour', now()),
  'invalid_code',
  'sending a flagged code again returns the first answer');

-- 21. Another staff account cannot reuse someone else's save id.
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-0000000000f1","role":"authenticated"}', true);
select throws_ok(
  $$select public.redeem_offline_code('f4000000-0000-0000-0000-000000000002', 'AAAAAAA9', 'f2000000-0000-0000-0000-000000000002', 'qr', now() - interval '7 hours' + interval '10 seconds', now())$$,
  'P0001', 'duplicate_id', 'a save id belongs to one staff account');

-- 22. A suspended gym's saved codes are flagged.
reset role;
update public.gym_locations set status = 'suspended' where id = 'f2000000-0000-0000-0000-000000000002';
set local role authenticated;
select is(
  public.redeem_offline_code('f4000000-0000-0000-0000-00000000000b', 'AAAAAAA9', 'f2000000-0000-0000-0000-000000000002', 'qr',
    now() - interval '7 hours' + interval '10 seconds', now()),
  'location_unavailable',
  'a suspended gym''s saved codes are flagged');
reset role;
update public.gym_locations set status = 'approved' where id = 'f2000000-0000-0000-0000-000000000002';

-- 23, 24. The flagged list keeps one row per flagged save, with no member or code.
select is(
  (select count(*)::int from public.offline_rejections
     where gym_location_id in ('f2000000-0000-0000-0000-000000000001', 'f2000000-0000-0000-0000-000000000002')),
  8,
  'each flagged save is listed once');
select is(
  (select count(*)::int from information_schema.columns
     where table_schema = 'public' and table_name = 'offline_rejections'
       and column_name in ('member_id', 'code', 'token_hash', 'token_id')),
  0,
  'the flagged list holds no member or code');

-- 25. Many wrong saved codes block the staff account for a while, without storing more.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select count(*) from generate_series(1, 9) as g,
  lateral public.redeem_offline_code(gen_random_uuid(), 'WRONG' || g, 'f2000000-0000-0000-0000-000000000001', 'short_code',
    now() - interval '1 hour', now());
select is(
  public.redeem_offline_code(gen_random_uuid(), 'AAAAAAA9', 'f2000000-0000-0000-0000-000000000001', 'qr',
    now() - interval '7 hours' + interval '10 seconds', now()),
  'too_many_attempts',
  'ten wrong saved codes in an hour block the staff account');

-- 26. Members cannot read the flagged list.
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select throws_ok(
  $$select * from public.offline_rejections$$,
  '42501', null, 'members cannot read the flagged list');

-- 27. Non-administrators cannot use the admin list.
select throws_ok(
  $$select * from public.admin_list_offline_rejections()$$,
  '42501', null, 'non-administrators cannot list flagged visits');

-- 28. Administrators need the second sign-in step.
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-0000000000ad","role":"authenticated","aal":"aal1"}', true);
select throws_ok(
  $$select * from public.admin_list_offline_rejections()$$,
  '42501', 'second_step_required', 'administrators need two-step sign-in to list flagged visits');

-- 29, 30. Administrators see flagged visits with the gym, staff and reason.
select set_config('request.jwt.claims', '{"sub":"f0000000-0000-0000-0000-0000000000ad","role":"authenticated","aal":"aal2"}', true);
select is(
  (select count(*)::int from public.admin_list_offline_rejections()
     where partner_name = 'Offline Test Partner'),
  17,
  'administrators see every flagged visit');
select is(
  (select gym_name || ':' || staff_email || ':' || reason from public.admin_list_offline_rejections()
     where reason = 'too_old'),
  'Offline Gym G:offline-s@example.test:too_old',
  'a flagged visit shows the gym, staff and reason');

select * from finish();

rollback;
