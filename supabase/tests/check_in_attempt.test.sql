-- A check-in attempt id lets the desk resend a check-in whose reply was lost.
-- Uses made-up rows only. Everything runs in a transaction and is rolled back.

begin;

select plan(14);

-- M: member. S and T: staff at gym G.
insert into auth.users (id, email) values
  ('e9000000-0000-0000-0000-00000000000a', 'attempt-m@example.test'),
  ('e9000000-0000-0000-0000-0000000000f0', 'attempt-s@example.test'),
  ('e9000000-0000-0000-0000-0000000000f1', 'attempt-t@example.test');

update public.members set full_name = 'Member M'
  where id = 'e9000000-0000-0000-0000-00000000000a';

insert into public.partners (id, legal_name, status) values
  ('e9100000-0000-0000-0000-000000000001', 'Attempt Test Partner', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('e9200000-0000-0000-0000-000000000001', 'e9100000-0000-0000-0000-000000000001', 'Attempt Gym', 'Dubai', 'Test street', 'approved');
insert into public.gym_staff (user_id, gym_location_id) values
  ('e9000000-0000-0000-0000-0000000000f0', 'e9200000-0000-0000-0000-000000000001'),
  ('e9000000-0000-0000-0000-0000000000f1', 'e9200000-0000-0000-0000-000000000001');

insert into public.subscriptions (member_id, status, period_start, period_end) values
  ('e9000000-0000-0000-0000-00000000000a', 'active', now() - interval '1 day', now() + interval '30 days');

-- 1, 2. There is one check-in function, so the app's call is never ambiguous.
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = 'redeem_access_token'),
  1,
  'there is one online check-in function');
select ok(
  not has_function_privilege('anon', 'public.redeem_access_token(text, uuid, text, uuid)', 'execute'),
  'anon cannot check members in');

-- Members made directly here did not go through sign-up, so they agree to
-- the current consent wording, as every real member has.
update public.members set consent_version = 'draft-1', consented_at = now()
  where consent_version is null and deleted_at is null;

set local role authenticated;

-- 3, 4. An online check-in with an attempt id is admitted and stores the id.
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select set_config('test.code1', (select code from public.issue_access_token()), true);
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select is(
  (select result || ':' || member_name from public.redeem_access_token(
    current_setting('test.code1'), 'e9200000-0000-0000-0000-000000000001', 'qr',
    'e9300000-0000-0000-0000-000000000001')),
  'admitted:Member M',
  'an online check-in with an attempt id is admitted');
reset role;
select is(
  (select count(*)::int from public.check_ins where offline_id = 'e9300000-0000-0000-0000-000000000001'),
  1,
  'the visit keeps the attempt id');
set local role authenticated;

-- 5, 6. The reply was lost, so the desk saved it and sends it later: counted once, not flagged.
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select is(
  public.redeem_offline_code('e9300000-0000-0000-0000-000000000001', current_setting('test.code1'),
    'e9200000-0000-0000-0000-000000000001', 'qr', now(), now()),
  'admitted',
  'a check-in whose reply was lost is not flagged when sent again');
reset role;
select is(
  (select count(*)::int from public.check_ins where member_id = 'e9000000-0000-0000-0000-00000000000a')
  || ':' ||
  (select count(*)::int from public.offline_rejections where staff_id = 'e9000000-0000-0000-0000-0000000000f0'),
  '1:0',
  'one visit and nothing flagged');
set local role authenticated;

-- 7, 8. Trying the same attempt online again gives the same answer and no second visit.
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select is(
  (select result || ':' || member_name from public.redeem_access_token(
    current_setting('test.code1'), 'e9200000-0000-0000-0000-000000000001', 'qr',
    'e9300000-0000-0000-0000-000000000001')),
  'admitted:Member M',
  'retrying the same attempt online returns the first answer');
reset role;
select is(
  (select count(*)::int from public.check_ins where member_id = 'e9000000-0000-0000-0000-00000000000a'),
  1,
  'retrying does not count a second visit');
set local role authenticated;

-- 9. A copy of the same code, saved as a new attempt, is still flagged.
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select is(
  public.redeem_offline_code('e9300000-0000-0000-0000-000000000002', current_setting('test.code1'),
    'e9200000-0000-0000-0000-000000000001', 'qr', now(), now()),
  'already_used',
  'a copied code is still flagged');

-- 10. A copy tried online as a new attempt is refused.
select is(
  (select result from public.redeem_access_token(
    current_setting('test.code1'), 'e9200000-0000-0000-0000-000000000001', 'qr',
    'e9300000-0000-0000-0000-000000000003')),
  'already_used',
  'a copied code is refused online');

-- 11. Another staff account cannot use someone else's attempt id.
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-0000000000f1","role":"authenticated"}', true);
select throws_ok(
  $$select * from public.redeem_access_token(current_setting('test.code1'), 'e9200000-0000-0000-0000-000000000001', 'qr', 'e9300000-0000-0000-0000-000000000001')$$,
  'P0001', 'duplicate_id', 'an attempt id belongs to one staff account');

-- 12. An attempt id already flagged offline cannot be reused online.
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select throws_ok(
  $$select * from public.redeem_access_token(current_setting('test.code1'), 'e9200000-0000-0000-0000-000000000001', 'qr', 'e9300000-0000-0000-0000-000000000002')$$,
  'P0001', 'duplicate_id', 'a flagged attempt id cannot be reused');

-- 13, 14. Older apps that send no attempt id still work.
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select set_config('test.code2', (select code from public.issue_access_token()), true);
select set_config('request.jwt.claims', '{"sub":"e9000000-0000-0000-0000-0000000000f0","role":"authenticated"}', true);
select is(
  (select result from public.redeem_access_token(
    current_setting('test.code2'), 'e9200000-0000-0000-0000-000000000001', 'short_code')),
  'admitted',
  'a check-in without an attempt id still works');
reset role;
select is(
  (select count(*)::int from public.check_ins
     where member_id = 'e9000000-0000-0000-0000-00000000000a' and offline_id is null),
  1,
  'a check-in without an attempt id stores none');

select * from finish();

rollback;
