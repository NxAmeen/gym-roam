-- Account deletion: a member asks, can change their mind for 10 days, and then the
-- login and personal details are erased while visit history stays.
-- Uses made-up rows only. Everything runs in a transaction and is rolled back.

begin;

select plan(26);

-- A: asks to be deleted. B: deleted directly by an administrator. C: asked 9 days ago.
insert into auth.users (id, email, raw_user_meta_data) values
  ('e0000000-0000-0000-0000-00000000000a', 'delete-a@example.test',
   '{"full_name":"Member A","emirate_of_residence":"Dubai","consent_version":"draft-1"}'),
  ('e0000000-0000-0000-0000-00000000000b', 'delete-b@example.test', '{"full_name":"Member B"}'),
  ('e0000000-0000-0000-0000-00000000000c', 'delete-c@example.test', '{"full_name":"Member C"}');

update public.members set phone = '000'
  where id = 'e0000000-0000-0000-0000-00000000000a';

insert into public.partners (id, legal_name, status) values
  ('e1000000-0000-0000-0000-000000000001', 'Deletion Test Partner', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('e2000000-0000-0000-0000-000000000001', 'e1000000-0000-0000-0000-000000000001', 'Test Gym', 'Dubai', 'Test street', 'approved');
insert into public.subscriptions (member_id, status, period_start, period_end) values
  ('e0000000-0000-0000-0000-00000000000a', 'active', now() - interval '1 day', now() + interval '30 days');
insert into public.access_tokens (id, member_id, token_hash, expires_at) values
  ('e3000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-00000000000a', 'test-hash', now() + interval '1 minute');
insert into public.check_ins (member_id, gym_location_id, verification_method, verified_by, token_id) values
  ('e0000000-0000-0000-0000-00000000000a', 'e2000000-0000-0000-0000-000000000001', 'qr',
   'e4000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001');

update public.members set deletion_requested_at = now() - interval '9 days'
  where id = 'e0000000-0000-0000-0000-00000000000c';

-- The login system keeps its own log, with the email in it. One entry is A's own
-- action, one is an administrator acting on A.
insert into auth.audit_log_entries (instance_id, id, payload, ip_address) values
  ('00000000-0000-0000-0000-000000000000', 'e5000000-0000-0000-0000-000000000001',
   '{"action":"login","actor_id":"e0000000-0000-0000-0000-00000000000a","actor_username":"delete-a@example.test"}', '10.0.0.1'),
  ('00000000-0000-0000-0000-000000000000', 'e5000000-0000-0000-0000-000000000002',
   '{"action":"user_modified","actor_id":"e6000000-0000-0000-0000-000000000001","traits":{"user_id":"e0000000-0000-0000-0000-00000000000a","user_email":"delete-a@example.test"}}', '10.0.0.2');

-- 1-3. Only signed-in members can ask or cancel, and no client can run the daily job.
select ok(not has_function_privilege('anon', 'public.request_account_deletion()', 'execute'),
  'anon cannot ask for deletion');
select ok(not has_function_privilege('anon', 'public.cancel_account_deletion()', 'execute'),
  'anon cannot cancel a deletion');
select ok(not has_function_privilege('authenticated', 'private.delete_due_accounts()', 'execute'),
  'members cannot run the deletion job');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);

-- 4-5. Asking returns the deletion date and records the request.
select is(
  public.request_account_deletion(),
  now() + interval '10 days',
  'the member is told the account will be deleted in 10 days');
select is(
  (select deletion_requested_at from public.members),
  now(),
  'the member can see their own request');

-- 6. Asking again must not push the date back.
reset role;
update public.members set deletion_requested_at = now() - interval '2 days'
  where id = 'e0000000-0000-0000-0000-00000000000a';
set local role authenticated;
select is(
  public.request_account_deletion(),
  now() + interval '8 days',
  'asking twice keeps the first date');

-- 7-8. Members cannot write the dates themselves.
select throws_ok(
  $$update public.members set deletion_requested_at = now() - interval '30 days'$$,
  '42501', null, 'a member cannot backdate a request');
select throws_ok(
  $$update public.members set deleted_at = now()$$,
  '42501', null, 'a member cannot mark themselves deleted');

-- 9. Cancel clears the request.
select public.cancel_account_deletion();
select is(
  (select deletion_requested_at from public.members),
  null,
  'cancelling clears the request');

-- 10. Another member is not affected.
select public.request_account_deletion();
reset role;
select is(
  (select deletion_requested_at from public.members where id = 'e0000000-0000-0000-0000-00000000000b'),
  null,
  'a request only affects the member who made it');

-- 11. The job deletes accounts that are due, and only those.
update public.members set deletion_requested_at = now() - interval '11 days'
  where id = 'e0000000-0000-0000-0000-00000000000a';
select is(private.delete_due_accounts(), 1, 'one account is due');

-- 12-17. The login and identity are gone, the history stays.
select is(
  (select count(*)::int from auth.users where id = 'e0000000-0000-0000-0000-00000000000a'),
  0, 'the login is removed');
select ok(
  (select full_name is null and phone is null and email is null
      and emirate_of_residence is null and deleted_at is not null
     from public.members where id = 'e0000000-0000-0000-0000-00000000000a'),
  'name, phone, email and Emirate are erased');
select is(
  (select count(*)::int from public.check_ins where member_id = 'e0000000-0000-0000-0000-00000000000a'),
  1, 'the visit record stays');
select is(
  (select status from public.subscriptions where member_id = 'e0000000-0000-0000-0000-00000000000a'),
  'lapsed', 'the subscription record stays, and is ended');
select is(
  (select count(*)::int from public.access_tokens where member_id = 'e0000000-0000-0000-0000-00000000000a'),
  0, 'unused check-in codes are removed');
select is(
  (select full_name from public.members where id = 'e0000000-0000-0000-0000-00000000000c'),
  'Member C', 'an account asked 9 days ago is not deleted yet');

-- The login system's log keeps its entries, but not who the member was.
select is(
  (select count(*)::int from auth.audit_log_entries
     where payload::text like '%delete-a@example.test%'),
  0, 'the email is removed from the login log');
select is(
  (select array_agg(ip_address::text order by id) from auth.audit_log_entries
     where id in ('e5000000-0000-0000-0000-000000000001', 'e5000000-0000-0000-0000-000000000002')),
  array['', '10.0.0.2'],
  'the member''s network address is removed, the administrator''s is kept');

-- 18-19. The steps are logged, without personal details.
select is(
  (select array_agg(action order by id) from public.audit_log
     where entity = 'members' and entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  array['deletion_requested', 'deletion_cancelled', 'deletion_requested', 'account_deleted'],
  'request, cancel and deletion are logged');
select ok(
  (select bool_and(before is null and after is null) from public.audit_log where entity = 'members'),
  'the log holds no member details');

-- 20. A login removed by an administrator is erased the same way.
delete from auth.users where id = 'e0000000-0000-0000-0000-00000000000b';
select ok(
  (select full_name is null and email is null and deleted_at is not null
     from public.members where id = 'e0000000-0000-0000-0000-00000000000b'),
  'deleting the login directly also erases the details');

-- 21-22. A sign-in token that has not expired yet cannot be used to undo it.
set local role authenticated;
update public.members set full_name = 'Back again';
select is(public.request_account_deletion(), null, 'a deleted member cannot make a request');
reset role;
select is(
  (select full_name from public.members where id = 'e0000000-0000-0000-0000-00000000000a'),
  null, 'a deleted member cannot write their name back');

-- 23-24. The job is scheduled once a day.
select is(
  (select count(*)::int from cron.job where jobname = 'delete-due-accounts'),
  1, 'the daily job is scheduled');
select is(
  (select command from cron.job where jobname = 'delete-due-accounts'),
  'select private.delete_due_accounts()', 'the job runs the deletion function');

select * from finish();

rollback;
