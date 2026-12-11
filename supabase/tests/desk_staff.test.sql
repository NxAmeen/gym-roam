-- Administrators add and remove front-desk staff for a branch. A removed person
-- cannot admit anyone, and their unsent offline saves are flagged, not lost.
-- Uses made-up rows only. Everything is rolled back.

begin;

select plan(22);

-- A: administrator. S: becomes staff. X: never staff. M: member with a code.
insert into auth.users (id, email) values
  ('a7000000-0000-0000-0000-00000000000a', 'ds-a@example.test'),
  ('a7000000-0000-0000-0000-00000000000f', 'ds-s@example.test'),
  ('a7000000-0000-0000-0000-0000000000ee', 'ds-x@example.test'),
  ('a7000000-0000-0000-0000-00000000000e', 'ds-m@example.test');
insert into public.admins (id) values ('a7000000-0000-0000-0000-00000000000a');

insert into public.partners (id, legal_name, status) values
  ('a7100000-0000-0000-0000-000000000001', 'Desk Test Partner', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('a7200000-0000-0000-0000-000000000001', 'a7100000-0000-0000-0000-000000000001', 'Desk Branch', 'Dubai', '1 Test Street', 'approved');

insert into public.subscriptions (member_id, status, period_start, period_end) values
  ('a7000000-0000-0000-0000-00000000000e', 'active', now() - interval '10 days', now() + interval '20 days');
-- A made-up code, valid now, stored as a hash.
insert into public.access_tokens (member_id, token_hash, issued_at, expires_at) values
  ('a7000000-0000-0000-0000-00000000000e',
   encode(sha256(convert_to('DESKAAA2', 'utf8')), 'hex'), now() - interval '10 seconds', now() + interval '50 seconds');

-- 1-3. Signed-out users cannot call anything.
select ok(not has_function_privilege('anon', 'public.admin_list_staff()', 'execute'),
  'anon cannot list staff');
select ok(not has_function_privilege('anon', 'public.admin_add_staff(uuid, text)', 'execute'),
  'anon cannot add staff');
select ok(not has_table_privilege('authenticated', 'public.former_gym_staff', 'select'),
  'signed-in users cannot read former staff');

set local role authenticated;

-- 4-5. Only administrators with the second sign-in step.
select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-00000000000e","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$select public.admin_add_staff('a7200000-0000-0000-0000-000000000001', 'ds-s@example.test')$$,
  '42501', 'not_admin', 'a member cannot add staff');
select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal1"}', true);
select throws_ok($$select public.admin_add_staff('a7200000-0000-0000-0000-000000000001', 'ds-s@example.test')$$,
  '42501', 'second_step_required', 'adding staff needs the second sign-in step');

select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);

-- 6-7. Unknown email or branch.
select throws_ok($$select public.admin_add_staff('a7200000-0000-0000-0000-000000000001', 'nobody@example.test')$$,
  'P0001', 'account_not_found', 'an email with no account is refused');
select throws_ok($$select public.admin_add_staff(gen_random_uuid(), 'ds-s@example.test')$$,
  'P0001', 'not_found', 'an unknown branch is refused');

-- 8-9. Adding, with the email typed loosely, and listing.
select lives_ok($$select public.admin_add_staff('a7200000-0000-0000-0000-000000000001', '  DS-S@example.test ')$$,
  'an administrator adds staff by email');
select results_eq(
  $$select gym_location_id, email from public.admin_list_staff()
      where gym_location_id = 'a7200000-0000-0000-0000-000000000001'$$,
  $$values ('a7200000-0000-0000-0000-000000000001'::uuid, 'ds-s@example.test'::text)$$,
  'the new staff member is listed with their branch');

-- 10. A member cannot list staff.
select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-00000000000e","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$select * from public.admin_list_staff()$$,
  '42501', 'not_admin', 'a member cannot list staff');

-- 11. The new staff member can save offline at the desk: one save is admitted.
select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-00000000000f","role":"authenticated"}', true);
select is(public.redeem_offline_code('a7300000-0000-0000-0000-000000000001', 'DESKAAA2',
    'a7200000-0000-0000-0000-000000000001', 'qr', now() - interval '5 seconds', now()),
  'admitted', 'staff added on the dashboard can admit members');

-- 12-13. Removing.
select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$select public.admin_remove_staff('a7200000-0000-0000-0000-000000000001', 'a7000000-0000-0000-0000-00000000000f')$$,
  'an administrator removes staff');
select is((select count(*)::int from public.admin_list_staff()
             where gym_location_id = 'a7200000-0000-0000-0000-000000000001'), 0,
  'the removed person is no longer listed');

-- 14. A removed person cannot admit anyone live.
select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-00000000000f","role":"authenticated"}', true);
select is((select result from public.redeem_access_token('DESKAAA2', 'a7200000-0000-0000-0000-000000000001', 'qr')),
  'not_staff', 'a removed person cannot check anyone in');

-- 15-17. Their unsent offline save is refused and flagged once, even if resent.
select is(public.redeem_offline_code('a7300000-0000-0000-0000-000000000002', 'ANYTHING',
    'a7200000-0000-0000-0000-000000000001', 'short_code', now() - interval '2 hours', now()),
  'staff_removed', 'a removed person''s offline save is refused');
select is(public.redeem_offline_code('a7300000-0000-0000-0000-000000000002', 'ANYTHING',
    'a7200000-0000-0000-0000-000000000001', 'short_code', now() - interval '2 hours', now()),
  'staff_removed', 'a resend gets the same answer');
select is(public.redeem_offline_code('a7300000-0000-0000-0000-000000000001', 'DESKAAA2',
    'a7200000-0000-0000-0000-000000000001', 'qr', now() - interval '5 seconds', now()),
  'admitted', 'a save admitted before removal keeps its answer when resent');

-- 18. Recorded once.
reset role;
select results_eq(
  $$select count(*)::int from public.offline_rejections
      where staff_id = 'a7000000-0000-0000-0000-00000000000f' and reason = 'staff_removed'$$,
  $$values (1)$$, 'the refused save is recorded once for administrators');

-- 19-20. Someone who was never staff there leaves no record.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-0000000000ee","role":"authenticated"}', true);
select is(public.redeem_offline_code(gen_random_uuid(), 'ANYTHING',
    'a7200000-0000-0000-0000-000000000001', 'qr', now() - interval '1 minute', now()),
  'not_staff', 'someone never on staff gets not_staff');
reset role;
select is((select count(*)::int from public.offline_rejections
             where staff_id = 'a7000000-0000-0000-0000-0000000000ee'), 0,
  'nothing is recorded for someone never on staff');

-- 21. Removal is logged.
select ok(exists (
  select 1 from public.audit_log
    where entity = 'gym_staff' and action = 'DELETE'
      and before ->> 'user_id' = 'a7000000-0000-0000-0000-00000000000f'),
  'the removal is logged');

-- 22. Adding them back works again.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select public.admin_add_staff('a7200000-0000-0000-0000-000000000001', 'ds-s@example.test');
select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-00000000000f","role":"authenticated"}', true);
select is((select result from public.redeem_access_token('ZZZZZZZZ', 'a7200000-0000-0000-0000-000000000001', 'qr')),
  'invalid_code', 'someone added back is staff again');

select * from finish();

rollback;
