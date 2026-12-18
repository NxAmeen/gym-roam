-- Members report a visit or membership they think is wrong. Administrators
-- answer with a note; the records themselves never change. Reports are erased
-- with the account. Uses made-up rows only. Everything is rolled back.

begin;

select plan(30);

-- A, B, C: members (C has asked for deletion). AD: administrator.
insert into auth.users (id, email) values
  ('d7000000-0000-0000-0000-00000000000a', 'rr-a@example.test'),
  ('d7000000-0000-0000-0000-00000000000b', 'rr-b@example.test'),
  ('d7000000-0000-0000-0000-00000000000c', 'rr-c@example.test'),
  ('d7000000-0000-0000-0000-0000000000ad', 'rr-admin@example.test');
insert into public.admins (id) values ('d7000000-0000-0000-0000-0000000000ad');
update public.members set deletion_requested_at = now()
  where id = 'd7000000-0000-0000-0000-00000000000c';

insert into public.plans (id, name, price) values
  ('d7200000-0000-0000-0000-000000000001', 'Report Test Plan', 300);
insert into public.partners (id, legal_name, status) values
  ('d7300000-0000-0000-0000-000000000001', 'Report Test Partner', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('d7400000-0000-0000-0000-000000000001', 'd7300000-0000-0000-0000-000000000001',
   'Report Test Branch', 'Sharjah', '1 Test Street', 'approved');

insert into public.subscriptions (id, member_id, plan_id, status, period_start, period_end) values
  ('d7500000-0000-0000-0000-00000000000a', 'd7000000-0000-0000-0000-00000000000a',
   'd7200000-0000-0000-0000-000000000001', 'active', '2026-01-01 00:00+04', '2026-02-01 00:00+04');

-- A's visits 1 to 5, B's visit, C's visit.
insert into public.check_ins (id, member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id)
select ('d7600000-0000-0000-0000-00000000000' || n)::uuid, 'd7000000-0000-0000-0000-00000000000a',
       'd7400000-0000-0000-0000-000000000001', ('2026-01-0' || n || ' 10:00+04')::timestamptz, 'qr',
       'd7000000-0000-0000-0000-0000000000ad', gen_random_uuid()
from generate_series(1, 5) as n;
insert into public.check_ins (id, member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id) values
  ('d7600000-0000-0000-0000-0000000000bb', 'd7000000-0000-0000-0000-00000000000b',
   'd7400000-0000-0000-0000-000000000001', '2026-01-06 10:00+04', 'qr',
   'd7000000-0000-0000-0000-0000000000ad', gen_random_uuid()),
  ('d7600000-0000-0000-0000-0000000000cc', 'd7000000-0000-0000-0000-00000000000c',
   'd7400000-0000-0000-0000-000000000001', '2026-01-07 10:00+04', 'qr',
   'd7000000-0000-0000-0000-0000000000ad', gen_random_uuid());

-- 1-3. The table exists, is locked down, and signed-out users cannot report.
select has_table('public', 'record_reports', 'the reports table exists');
select ok((select relrowsecurity from pg_class where oid = 'public.record_reports'::regclass),
  'row-level security is on');
select ok(not has_function_privilege('anon', 'public.report_record(text, uuid, text)', 'execute'),
  'signed-out users cannot report');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d7000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);

-- 4. No direct access to the table.
select throws_ok($$select * from public.record_reports$$, '42501', null,
  'members cannot read the table directly');

-- 5-6. A reports a visit and a membership of their own.
select isnt(public.report_record('visit', 'd7600000-0000-0000-0000-000000000001', 'I was not there that day.'),
  null, 'a member reports their own visit');
select isnt(public.report_record('membership', 'd7500000-0000-0000-0000-00000000000a', 'The price is wrong.'),
  null, 'a member reports their own membership');

-- 7-11. What is refused.
select throws_ok($$select public.report_record('visit', 'd7600000-0000-0000-0000-0000000000bb', 'Not mine.')$$,
  'P0001', 'record_not_found', 'another member''s visit cannot be reported');
select throws_ok($$select public.report_record('visit', 'd7600000-0000-0000-0000-000000000001', 'Again.')$$,
  'P0001', 'already_reported', 'a record with an open report cannot be reported again');
select throws_ok($$select public.report_record('visit', 'd7600000-0000-0000-0000-000000000002', '   ')$$,
  'P0001', 'note_required', 'an empty note is refused');
select throws_ok(format($$select public.report_record('visit', 'd7600000-0000-0000-0000-000000000002', %L)$$, repeat('x', 501)),
  'P0001', 'note_too_long', 'a note over 500 characters is refused');
select throws_ok($$select public.report_record('workout', 'd7600000-0000-0000-0000-000000000002', 'Wrong.')$$,
  'P0001', 'bad_kind', 'only visits and memberships can be reported');

-- 12. At most 5 open reports.
select public.report_record('visit', ('d7600000-0000-0000-0000-00000000000' || n)::uuid, 'Wrong visit.')
from generate_series(2, 4) as n;
select throws_ok($$select public.report_record('visit', 'd7600000-0000-0000-0000-000000000005', 'One more.')$$,
  'P0001', 'too_many_open', 'a sixth open report is refused');

-- 13. The member sees only their own reports, open.
select results_eq(
  $$select count(*)::int, bool_and(status = 'open') from public.my_reports()$$,
  $$values (5, true)$$,
  'a member sees their own five open reports');

-- 14-15. The copy of their data gives each visit and membership its id.
select is(
  jsonb_path_query_array(public.my_data(), '$.memberships[*].id'),
  '["d7500000-0000-0000-0000-00000000000a"]'::jsonb,
  'the data copy carries membership ids');
select ok(
  jsonb_path_exists(public.my_data(), '$.visits[*] ? (@.id == "d7600000-0000-0000-0000-000000000001")'),
  'the data copy carries visit ids');

-- 16. Members cannot use the administrator functions.
select throws_ok($$select * from public.admin_list_record_reports()$$,
  '42501', 'not_admin', 'members cannot list reports');

-- 17. B sees none of A's reports.
select set_config('request.jwt.claims', '{"sub":"d7000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
select is((select count(*)::int from public.my_reports()), 0, 'another member sees none of them');

-- 18. A member waiting for deletion can still report.
select set_config('request.jwt.claims', '{"sub":"d7000000-0000-0000-0000-00000000000c","role":"authenticated"}', true);
select isnt(public.report_record('visit', 'd7600000-0000-0000-0000-0000000000cc', 'Not me.'),
  null, 'a member waiting for deletion can report');

-- 19. Administrators need the second sign-in step.
select set_config('request.jwt.claims', '{"sub":"d7000000-0000-0000-0000-0000000000ad","role":"authenticated"}', true);
select throws_ok($$select * from public.admin_list_record_reports()$$,
  '42501', 'second_step_required', 'administrators need two-step sign-in');

select set_config('request.jwt.claims', '{"sub":"d7000000-0000-0000-0000-0000000000ad","role":"authenticated","aal":"aal2"}', true);

-- 20-21. The list shows who and which record.
select results_eq(
  $$select member_email, gym_name, emirate, note from public.admin_list_record_reports()
    where kind = 'visit' and checked_in_at = '2026-01-01 10:00+04'$$,
  $$values ('rr-a@example.test'::text, 'Report Test Branch'::text, 'Sharjah'::text, 'I was not there that day.'::text)$$,
  'administrators see the member, the gym and the note');
select results_eq(
  $$select plan_name, period_start from public.admin_list_record_reports() where kind = 'membership'$$,
  $$values ('Report Test Plan'::text, '2026-01-01 00:00+04'::timestamptz)$$,
  'administrators see the plan and dates of a reported membership');

-- 22-25. Answering a report.
select set_config('test.report',
  (select id::text from public.admin_list_record_reports()
    where kind = 'visit' and checked_in_at = '2026-01-01 10:00+04'), true);
select throws_ok(format($$select public.admin_resolve_record_report(%L, 'deleted', 'Done.')$$, current_setting('test.report')),
  'P0001', 'bad_outcome', 'only fixed or not a mistake');
select throws_ok(format($$select public.admin_resolve_record_report(%L, 'fixed', ' ')$$, current_setting('test.report')),
  'P0001', 'reply_required', 'a reply is required');
select lives_ok(format($$select public.admin_resolve_record_report(%L, 'not_a_mistake', 'The desk scanned your code at 10:00.')$$, current_setting('test.report')),
  'an administrator answers a report');
select throws_ok(format($$select public.admin_resolve_record_report(%L, 'fixed', 'Again.')$$, current_setting('test.report')),
  'P0001', 'already_resolved', 'an answered report cannot be answered again');

reset role;

-- 26. The visits themselves are unchanged.
select is((select count(*)::int from public.check_ins where member_id = 'd7000000-0000-0000-0000-00000000000a'),
  5, 'answering changes no visit');

-- 27. Reports and answers are in the audit log, without the note or reply.
select results_eq(
  $$select action, count(*)::int, bool_and(before is null and after is null) from public.audit_log
    where action in ('record_reported', 'record_report_resolved')
      and actor_id in ('d7000000-0000-0000-0000-00000000000a', 'd7000000-0000-0000-0000-0000000000ad')
    group by action order by action$$,
  $$values ('record_report_resolved'::text, 1, true), ('record_reported'::text, 5, true)$$,
  'reports and answers are logged without their text');

-- 28. The member sees the answer.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d7000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select results_eq(
  $$select status, reply from public.my_reports() where record_id = 'd7600000-0000-0000-0000-000000000001'$$,
  $$values ('not_a_mistake'::text, 'The desk scanned your code at 10:00.'::text)$$,
  'the member sees the answer');
reset role;

-- 29-30. Erasing the account erases the reports.
delete from auth.users where id = 'd7000000-0000-0000-0000-00000000000a';
select is((select count(*)::int from public.record_reports where member_id = 'd7000000-0000-0000-0000-00000000000a'),
  0, 'reports are erased with the account');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d7000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select throws_ok($$select public.report_record('visit', 'd7600000-0000-0000-0000-000000000005', 'After.')$$,
  'P0001', 'no_account', 'an erased account cannot report');

select * from finish();

rollback;
