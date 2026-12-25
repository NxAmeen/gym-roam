-- Workouts are for active members, history is private, and only administrators
-- add or approve. Uses made-up rows only. Everything is rolled back.

begin;

select plan(36);

-- A and C: active members. B: no membership. D: administrator.
insert into auth.users (id, email) values
  ('d0000000-0000-0000-0000-00000000000a', 'wo-a@example.test'),
  ('d0000000-0000-0000-0000-00000000000b', 'wo-b@example.test'),
  ('d0000000-0000-0000-0000-00000000000c', 'wo-c@example.test'),
  ('d0000000-0000-0000-0000-00000000000d', 'wo-d@example.test');
insert into public.admins (id) values ('d0000000-0000-0000-0000-00000000000d');
insert into public.subscriptions (member_id, status, period_start, period_end) values
  ('d0000000-0000-0000-0000-00000000000a', 'active', now() - interval '1 day', now() + interval '20 days'),
  ('d0000000-0000-0000-0000-00000000000c', 'active', now() - interval '1 day', now() + interval '20 days');

insert into public.workouts (id, title, level, duration_min, category, status, source) values
  ('d1000000-0000-0000-0000-000000000001', 'Test Approved', 'beginner', 30, 'Strength', 'approved', 'own'),
  ('d1000000-0000-0000-0000-000000000002', 'Test Pending', 'beginner', 20, 'Strength', 'pending', 'own'),
  ('d1000000-0000-0000-0000-000000000003', 'Test Hidden', 'beginner', 20, 'Strength', 'hidden', 'own');
insert into public.workout_exercises (workout_id, position, name, sets, reps) values
  ('d1000000-0000-0000-0000-000000000001', 1, 'Squat', 3, '10'),
  ('d1000000-0000-0000-0000-000000000001', 2, 'Plank', 3, '30 seconds'),
  ('d1000000-0000-0000-0000-000000000002', 1, 'Lunge', 3, '10');

-- 1-3. Signed-out users get nothing.
select ok(not has_any_column_privilege('anon', 'public.workouts', 'select'),
  'anon cannot read workouts');
select ok(not has_function_privilege('anon', 'public.log_workout(uuid, uuid)', 'execute'),
  'anon cannot log a workout');
select ok(not has_function_privilege('anon', 'public.admin_add_workout(text, text, integer, text, text, jsonb)', 'execute'),
  'anon cannot add a workout');

-- Members made directly here did not go through sign-up, so they agree to
-- the current consent wording, as every real member has.
update public.members set consent_version = 'draft-1', consented_at = now()
  where consent_version is null and deleted_at is null;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);

-- 4-6. A member sees approved workouts and their exercises only.
select results_eq(
  $$select title from public.workouts where id::text like 'd1000000%'$$,
  $$values ('Test Approved'::text)$$,
  'a member sees only approved workouts');
select is(
  (select count(*)::int from public.workout_exercises
     where workout_id = 'd1000000-0000-0000-0000-000000000001'),
  2, 'a member sees the exercises of an approved workout');
select is(
  (select count(*)::int from public.workout_exercises
     where workout_id = 'd1000000-0000-0000-0000-000000000002'),
  0, 'a member does not see exercises of an unapproved workout');

-- 7-9. Logging.
select lives_ok($$select public.log_workout('d1000000-0000-0000-0000-000000000001')$$,
  'a member can log an approved workout');
select results_eq(
  $$select title, duration_min from public.my_workout_history()$$,
  $$values ('Test Approved'::text, 30)$$,
  'it appears in their history');
select throws_ok($$select public.log_workout('d1000000-0000-0000-0000-000000000002')$$,
  'P0001', 'not_found', 'an unapproved workout cannot be logged');
-- Sent again after a lost reply, with the same id. Undone afterwards.
savepoint sent_again;
select lives_ok($$select public.log_workout('d1000000-0000-0000-0000-000000000001', 'd3000000-0000-0000-0000-000000000001')
  from generate_series(1, 2)$$, 'the same log can be sent twice');
select is((select count(*)::int from public.my_workout_history()), 2,
  'and is counted once, next to the earlier one');
rollback to sent_again;

-- 10-12. Members cannot write the tables directly.
select throws_ok(
  $$insert into public.workout_logs (member_id, workout_id, duration_min)
    values ('d0000000-0000-0000-0000-00000000000a', 'd1000000-0000-0000-0000-000000000001', 999)$$,
  '42501', null, 'a member cannot write a log directly');
select throws_ok($$delete from public.workout_logs$$,
  '42501', null, 'a member cannot delete logs');
select throws_ok($$update public.workouts set title = 'Changed'$$,
  '42501', null, 'a member cannot change a workout');

-- 13-15. Admin actions are refused.
select throws_ok(
  $$select public.admin_add_workout('X', 'beginner', 10, 'Strength', 'own', '[{"name":"Squat","sets":1,"reps":"1"}]')$$,
  '42501', 'not_admin', 'a member cannot add a workout');
select throws_ok($$select * from public.admin_list_workouts()$$,
  '42501', 'not_admin', 'a member cannot list all workouts');
select throws_ok($$select public.admin_set_workout_status('d1000000-0000-0000-0000-000000000002', 'approved')$$,
  '42501', 'not_admin', 'a member cannot approve a workout');

-- 16-17. Another member cannot see A's history.
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000c","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.workout_logs), 0,
  'a member cannot read another member''s logs');
select is((select count(*)::int from public.my_workout_history()), 0,
  'another member''s history is empty');

-- 18-20. Without a membership: no workouts and no logging.
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000b","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.workouts), 0,
  'without a membership no workouts are visible');
select is((select count(*)::int from public.workout_exercises), 0,
  'without a membership no exercises are visible');
select throws_ok($$select public.log_workout('d1000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_member', 'without a membership nothing can be logged');

-- 21-22. A lapsed member keeps their history but loses the workouts.
reset role;
update public.subscriptions set status = 'lapsed'
  where member_id = 'd0000000-0000-0000-0000-00000000000a';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.workouts), 0,
  'a lapsed member sees no workouts');
select is((select count(*)::int from public.my_workout_history()), 1,
  'a lapsed member still sees their history');

-- 23-28. The administrator adds a workout; it starts pending.
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal2"}', true);
select set_config('test.workout', public.admin_add_workout(
  '  New Workout  ', 'intermediate', 40, 'Cardio', 'own',
  '[{"name":"Row","sets":4,"reps":"2 minutes"},{"name":"Burpee","sets":3,"reps":"12"}]')::text, true);
select results_eq(
  $$select title, status, exercises -> 0 ->> 'name', jsonb_array_length(exercises)
      from public.admin_list_workouts() where id = current_setting('test.workout')::uuid$$,
  $$values ('New Workout'::text, 'pending'::text, 'Row'::text, 2)$$,
  'a new workout is pending, with its exercises in order');
select throws_ok(
  $$select public.admin_add_workout('  ', 'beginner', 10, 'Cardio', 'own', '[{"name":"Row","sets":1,"reps":"1"}]')$$,
  'P0001', 'name_required', 'a blank title is refused');
select throws_ok(
  $$select public.admin_add_workout('X', 'beginner', 10, 'Cardio', 'own', '[]')$$,
  'P0001', 'exercises_required', 'a workout needs an exercise');
select throws_ok(
  $$select public.admin_add_workout('X', 'beginner', 10, 'Cardio', 'own', '[{"name":" ","sets":1,"reps":"1"}]')$$,
  'P0001', 'exercises_required', 'a blank exercise name is refused');
select throws_ok(
  $$select public.admin_add_workout('X', 'expert', 10, 'Cardio', 'own', '[{"name":"Row","sets":1,"reps":"1"}]')$$,
  '23514', null, 'an unknown level is refused');
select throws_ok($$select public.admin_set_workout_status(gen_random_uuid(), 'approved')$$,
  'P0001', 'not_found', 'an unknown workout is refused');
select public.admin_set_workout_status(current_setting('test.workout')::uuid, 'approved');

-- 29. Approved, a member sees it.
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000c","role":"authenticated","aal":"aal2"}', true);
select is(
  (select count(*)::int from public.workouts where id = current_setting('test.workout')::uuid),
  1, 'an approved workout is visible');

-- 30. Hidden again, they do not.
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal2"}', true);
select public.admin_set_workout_status(current_setting('test.workout')::uuid, 'hidden');
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000c","role":"authenticated","aal":"aal2"}', true);
select is(
  (select count(*)::int from public.workouts where id = current_setting('test.workout')::uuid),
  0, 'a hidden workout disappears');

-- 31-32. Status changes are logged, and the log exists before erasure.
reset role;
select ok(exists (
  select 1 from public.audit_log
    where entity = 'workouts' and action = 'UPDATE'
      and entity_id = current_setting('test.workout')::uuid),
  'status changes are logged');
select is((select count(*)::int from public.workout_logs
             where member_id = 'd0000000-0000-0000-0000-00000000000a'), 1,
  'the log exists before erasure');
delete from auth.users where id = 'd0000000-0000-0000-0000-00000000000a';

-- 33-34. Erasing the account removes the history, and the rest still happens.
select is((select count(*)::int from public.workout_logs
             where member_id = 'd0000000-0000-0000-0000-00000000000a'), 0,
  'erasing the account removes workout history');
select ok((select deleted_at is not null from public.members
             where id = 'd0000000-0000-0000-0000-00000000000a'),
  'the rest of erasure still happens');

select * from finish();

rollback;
