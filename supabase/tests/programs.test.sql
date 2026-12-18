-- Training programs: weeks of approved workouts, for active members only.
-- Only administrators build and approve them. A member follows one at a time,
-- and progress comes from their workout log. Uses made-up rows only.
-- Everything is rolled back.

begin;

select plan(48);

-- A and C: active members. B: no membership. D: administrator.
insert into auth.users (id, email) values
  ('f6000000-0000-0000-0000-00000000000a', 'pg-a@example.test'),
  ('f6000000-0000-0000-0000-00000000000b', 'pg-b@example.test'),
  ('f6000000-0000-0000-0000-00000000000c', 'pg-c@example.test'),
  ('f6000000-0000-0000-0000-00000000000d', 'pg-d@example.test');
insert into public.admins (id) values ('f6000000-0000-0000-0000-00000000000d');
insert into public.subscriptions (member_id, status, period_start, period_end) values
  ('f6000000-0000-0000-0000-00000000000a', 'active', now() - interval '30 days', now() + interval '20 days'),
  ('f6000000-0000-0000-0000-00000000000c', 'active', now() - interval '30 days', now() + interval '20 days');

insert into public.workouts (id, title, level, duration_min, category, status, source) values
  ('f6100000-0000-0000-0000-000000000001', 'Prog One', 'beginner', 30, 'Strength', 'approved', 'own'),
  ('f6100000-0000-0000-0000-000000000002', 'Prog Two', 'beginner', 20, 'Cardio', 'approved', 'own'),
  ('f6100000-0000-0000-0000-000000000003', 'Prog Pending', 'beginner', 20, 'Cardio', 'pending', 'own');

-- 1-4. Signed-out users get nothing.
select ok(not has_any_column_privilege('anon', 'public.programs', 'select'),
  'anon cannot read programs');
select ok(not has_function_privilege('anon', 'public.start_program(uuid)', 'execute'),
  'anon cannot start a program');
select ok(not has_function_privilege('anon', 'public.my_program()', 'execute'),
  'anon cannot read a program''s progress');
select ok(not has_function_privilege('anon', 'public.admin_add_program(text, text, text, jsonb)', 'execute'),
  'anon cannot add a program');

-- Members made directly here did not go through sign-up, so they agree to
-- the current consent wording, as every real member has.
update public.members set consent_version = 'draft-1', consented_at = now()
  where consent_version is null and deleted_at is null;

set local role authenticated;

-- 5-10. A member cannot build programs or touch the tables directly.
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select throws_ok(
  $$select public.admin_add_program('X', 'beginner', 'own', '[["f6100000-0000-0000-0000-000000000001"]]')$$,
  '42501', 'not_admin', 'a member cannot add a program');
select throws_ok($$select * from public.admin_list_programs()$$,
  '42501', 'not_admin', 'a member cannot list all programs');
select throws_ok($$select public.admin_set_program_status(gen_random_uuid(), 'approved')$$,
  '42501', 'not_admin', 'a member cannot approve a program');
select throws_ok(
  $$select public.admin_update_program(gen_random_uuid(), 'X', 'beginner', 'own', '[["f6100000-0000-0000-0000-000000000001"]]')$$,
  '42501', 'not_admin', 'a member cannot edit a program');
select throws_ok(
  $$insert into public.programs (title, level, weeks, source) values ('X', 'beginner', 1, 'own')$$,
  '42501', null, 'a member cannot write programs directly');
select throws_ok($$select * from public.program_enrolments$$,
  '42501', null, 'a member cannot read enrolments directly');

-- 11-18. The administrator builds programs. They start pending.
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal2"}', true);
select set_config('test.p1', public.admin_add_program(
  '  Starter Plan  ', 'beginner', 'own',
  '[["f6100000-0000-0000-0000-000000000001","f6100000-0000-0000-0000-000000000002"],
    ["f6100000-0000-0000-0000-000000000001"]]')::text, true);
select results_eq(
  $$select title, status, weeks, jsonb_array_length(workouts),
           workouts -> 1 ->> 'title', (workouts -> 2 ->> 'week')::int
      from public.admin_list_programs() where id = current_setting('test.p1')::uuid$$,
  $$values ('Starter Plan'::text, 'pending'::text, 2, 3, 'Prog Two'::text, 2)$$,
  'a new program is pending, with its weeks and workouts in order');
select throws_ok(
  $$select public.admin_add_program('  ', 'beginner', 'own', '[["f6100000-0000-0000-0000-000000000001"]]')$$,
  'P0001', 'name_required', 'a blank title is refused');
select throws_ok(
  $$select public.admin_add_program('X', 'beginner', 'own', '[]')$$,
  'P0001', 'weeks_required', 'a program needs a week');
select throws_ok(
  $$select public.admin_add_program('X', 'beginner', 'own', '[[]]')$$,
  'P0001', 'weeks_required', 'a week needs a workout');
select throws_ok(
  $$select public.admin_add_program('X', 'beginner', 'own', (
      select jsonb_build_array(jsonb_agg(to_jsonb('f6100000-0000-0000-0000-000000000001'::text)))
      from generate_series(1, 8)))$$,
  'P0001', 'weeks_required', 'a week holds at most 7 workouts');
select throws_ok(
  $$select public.admin_add_program('X', 'beginner', 'own', (
      select jsonb_agg('["f6100000-0000-0000-0000-000000000001"]'::jsonb)
      from generate_series(1, 13)))$$,
  'P0001', 'weeks_required', 'a program has at most 12 weeks');
select throws_ok(
  $$select public.admin_add_program('X', 'beginner', 'own', '[["f6100000-0000-0000-0000-0000000000ff"]]')$$,
  'P0001', 'workout_not_found', 'an unknown workout is refused');
select throws_ok(
  $$select public.admin_add_program('X', 'beginner', 'own', '[["not a uuid"]]')$$,
  'P0001', 'workout_not_found', 'a malformed workout id is refused');

-- 19-21. A program waiting on an unapproved workout cannot be approved.
select set_config('test.p2', public.admin_add_program(
  'Waiting Plan', 'beginner', 'own', '[["f6100000-0000-0000-0000-000000000003"]]')::text, true);
select throws_ok(
  format($$select public.admin_set_program_status(%L, 'approved')$$, current_setting('test.p2')),
  'P0001', 'workouts_not_approved', 'approval waits for its workouts');
select results_eq(
  $$select waiting_on from public.admin_list_programs() where id = current_setting('test.p2')::uuid$$,
  $$values (array['Prog Pending']::text[])$$,
  'the dashboard says which workout it is waiting on');
select lives_ok(
  format($$select public.admin_set_program_status(%L, 'approved')$$, current_setting('test.p1')),
  'a program with approved workouts can be approved');

-- 22-23. A member sees the approved program and its workouts.
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select results_eq(
  $$select title, weeks from public.programs where id::text in (current_setting('test.p1'), current_setting('test.p2'))$$,
  $$values ('Starter Plan'::text, 2)$$,
  'a member sees only approved programs');
select is(
  (select count(*)::int from public.program_workouts where program_id = current_setting('test.p1')::uuid),
  3, 'a member sees the workouts in an approved program');

-- 24-26. Without a membership: nothing.
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000b","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.programs), 0,
  'without a membership no programs are visible');
select is((select count(*)::int from public.program_workouts), 0,
  'without a membership no program workouts are visible');
select throws_ok(
  format($$select public.start_program(%L)$$, current_setting('test.p1')),
  'P0001', 'not_member', 'without a membership a program cannot be started');

-- 27-29. Starting.
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select throws_ok(
  format($$select public.start_program(%L)$$, current_setting('test.p2')),
  'P0001', 'not_found', 'a program that is not approved cannot be started');
select lives_ok(
  format($$select public.start_program(%L)$$, current_setting('test.p1')),
  'a member can start an approved program');
select results_eq(
  $$select title, done, total, next_week, next_position, next_title, available from public.my_program()$$,
  $$values ('Starter Plan'::text, 0, 3, 1, 1, 'Prog One'::text, true)$$,
  'a new start has nothing done, and the first workout is next');

-- 30-33. Progress follows the workout log, in order, after the start.
reset role;
update public.program_enrolments set started_at = now() - interval '10 days'
  where member_id = 'f6000000-0000-0000-0000-00000000000a';
insert into public.workout_logs (member_id, workout_id, completed_at, duration_min) values
  -- Before the start: does not count.
  ('f6000000-0000-0000-0000-00000000000a', 'f6100000-0000-0000-0000-000000000001', now() - interval '11 days', 30),
  -- Second workout done before the first: does not count for the second place.
  ('f6000000-0000-0000-0000-00000000000a', 'f6100000-0000-0000-0000-000000000002', now() - interval '9 days', 20),
  ('f6000000-0000-0000-0000-00000000000a', 'f6100000-0000-0000-0000-000000000001', now() - interval '8 days', 30);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select results_eq(
  $$select done, next_week, next_position, next_title from public.my_program()$$,
  $$values (1, 1, 2, 'Prog Two'::text)$$,
  'logs before the start, or out of order, do not count');

reset role;
insert into public.workout_logs (member_id, workout_id, completed_at, duration_min) values
  ('f6000000-0000-0000-0000-00000000000a', 'f6100000-0000-0000-0000-000000000002', now() - interval '7 days', 20);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select results_eq(
  $$select done, next_week, next_position, next_title from public.my_program()$$,
  $$values (2, 2, 1, 'Prog One'::text)$$,
  'a workout repeated in the plan needs a new log, not the earlier one');

reset role;
insert into public.workout_logs (member_id, workout_id, completed_at, duration_min) values
  ('f6000000-0000-0000-0000-00000000000a', 'f6100000-0000-0000-0000-000000000001', now() - interval '6 days', 30);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select results_eq(
  $$select done, total, next_week, next_title from public.my_program()$$,
  $$values (3, 3, null::int, null::text)$$,
  'when every workout is done, nothing is next');

select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000c","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.my_program()), 0,
  'another member does not see A''s program');

-- 34-35. One program at a time: starting another ends the first.
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal2"}', true);
select set_config('test.p3', public.admin_add_program(
  'Cardio Plan', 'beginner', 'own', '[["f6100000-0000-0000-0000-000000000002"]]')::text, true);
select public.admin_set_program_status(current_setting('test.p3')::uuid, 'approved');
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select public.start_program(current_setting('test.p3')::uuid);
select results_eq(
  $$select title, done from public.my_program()$$,
  $$values ('Cardio Plan'::text, 0)$$,
  'the new program is the current one, and logs before it do not count');
reset role;
select is(
  (select count(*)::int from public.program_enrolments
     where member_id = 'f6000000-0000-0000-0000-00000000000a' and ended_at is null),
  1, 'only one program is open at a time');

-- 36-38. A lapsed member loses programs but keeps their progress.
update public.subscriptions set status = 'lapsed'
  where member_id = 'f6000000-0000-0000-0000-00000000000a';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.programs), 0,
  'a lapsed member sees no programs');
select results_eq(
  $$select title from public.my_program()$$,
  $$values ('Cardio Plan'::text)$$,
  'a lapsed member still sees their progress');
select throws_ok(
  format($$select public.start_program(%L)$$, current_setting('test.p3')),
  'P0001', 'not_member', 'a lapsed member cannot start a program');
reset role;
update public.subscriptions set status = 'active'
  where member_id = 'f6000000-0000-0000-0000-00000000000a';
set local role authenticated;

-- 39-40. Editing sends a program back to pending, and members lose it.
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal2"}', true);
select public.admin_update_program(current_setting('test.p1')::uuid, 'Starter Plan 2', 'beginner', 'own',
  '[["f6100000-0000-0000-0000-000000000002"]]');
select results_eq(
  $$select title, status, weeks, jsonb_array_length(workouts)
      from public.admin_list_programs() where id = current_setting('test.p1')::uuid$$,
  $$values ('Starter Plan 2'::text, 'pending'::text, 1, 1)$$,
  'an edited program is pending, with its new weeks');
select set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.programs where id = current_setting('test.p1')::uuid), 0,
  'an edited program disappears until approved again');

-- 41-42. A workout going back to pending hides the programs that use it.
reset role;
update public.workouts set status = 'pending' where id = 'f6100000-0000-0000-0000-000000000002';
set local role authenticated;
select is((select count(*)::int from public.programs where id = current_setting('test.p3')::uuid), 0,
  'a program waiting on a workout is hidden');
select results_eq(
  $$select available from public.my_program()$$,
  $$values (false)$$,
  'a member following it is told it is not available right now');

-- 43-44. Stopping. The record stays.
select lives_ok($$select public.stop_program()$$, 'a member can stop their program');
select is((select count(*)::int from public.my_program()), 0, 'nothing is current after stopping');

-- 45-46. The member's data copy lists the programs, and changes are audited.
select is(jsonb_array_length(public.my_data() -> 'programs'), 2,
  'the data copy lists the programs the member followed');
reset role;
select ok(exists (
  select 1 from public.audit_log
    where entity = 'programs' and action = 'UPDATE'
      and entity_id = current_setting('test.p1')::uuid),
  'program changes are logged');

-- 47-48. Erasing the account removes the program record, and the rest still happens.
delete from auth.users where id = 'f6000000-0000-0000-0000-00000000000a';
select is((select count(*)::int from public.program_enrolments
             where member_id = 'f6000000-0000-0000-0000-00000000000a'), 0,
  'erasing the account removes the program record');
select ok((select deleted_at is not null from public.members
             where id = 'f6000000-0000-0000-0000-00000000000a'),
  'the rest of erasure still happens');

select * from finish();

rollback;
