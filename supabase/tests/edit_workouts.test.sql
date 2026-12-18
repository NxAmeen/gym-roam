-- Administrators can edit a saved workout. An edited workout waits for
-- approval again. Uses made-up rows only. Everything is rolled back.

begin;

select plan(15);

-- A: active member. D: administrator.
insert into auth.users (id, email) values
  ('e0000000-0000-0000-0000-00000000000a', 'ew-a@example.test'),
  ('e0000000-0000-0000-0000-00000000000d', 'ew-d@example.test');
insert into public.admins (id) values ('e0000000-0000-0000-0000-00000000000d');
insert into public.subscriptions (member_id, status, period_start, period_end) values
  ('e0000000-0000-0000-0000-00000000000a', 'active', now() - interval '1 day', now() + interval '20 days');

insert into public.workouts (id, title, level, duration_min, category, status, source) values
  ('e1000000-0000-0000-0000-000000000001', 'Old Title', 'beginner', 30, 'Strength', 'approved', 'own');
insert into public.workout_exercises (workout_id, position, name, sets, reps) values
  ('e1000000-0000-0000-0000-000000000001', 1, 'Squat', 3, '10'),
  ('e1000000-0000-0000-0000-000000000001', 2, 'Plank', 3, '30 seconds');

-- 1. Signed-out users cannot call it.
select ok(not has_function_privilege('anon', 'public.admin_update_workout(uuid, text, text, integer, text, text, jsonb)', 'execute'),
  'anon cannot edit a workout');

-- The member logs the workout before it is edited.
-- Members made directly here did not go through sign-up, so they agree to
-- the current consent wording, as every real member has.
update public.members set consent_version = 'draft-1', consented_at = now()
  where consent_version is null and deleted_at is null;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select public.log_workout('e1000000-0000-0000-0000-000000000001');

-- 2. A member cannot edit.
select throws_ok(
  $$select public.admin_update_workout('e1000000-0000-0000-0000-000000000001',
      'X', 'beginner', 10, 'Cardio', 'own', '[{"name":"Row","sets":1,"reps":"1"}]')$$,
  '42501', 'not_admin', 'a member cannot edit a workout');

-- 3. An administrator without the second sign-in step cannot either.
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal1"}', true);
select throws_ok(
  $$select public.admin_update_workout('e1000000-0000-0000-0000-000000000001',
      'X', 'beginner', 10, 'Cardio', 'own', '[{"name":"Row","sets":1,"reps":"1"}]')$$,
  '42501', 'second_step_required', 'editing needs the second sign-in step');

select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-00000000000d","role":"authenticated","aal":"aal2"}', true);

-- 4-8. Bad input is refused.
select throws_ok(
  $$select public.admin_update_workout('e1000000-0000-0000-0000-000000000001',
      '  ', 'beginner', 10, 'Cardio', 'own', '[{"name":"Row","sets":1,"reps":"1"}]')$$,
  'P0001', 'name_required', 'a blank title is refused');
select throws_ok(
  $$select public.admin_update_workout('e1000000-0000-0000-0000-000000000001',
      'X', 'beginner', 10, 'Cardio', 'own', '[]')$$,
  'P0001', 'exercises_required', 'a workout needs an exercise');
select throws_ok(
  $$select public.admin_update_workout('e1000000-0000-0000-0000-000000000001',
      'X', 'beginner', 10, 'Cardio', 'own', '[{"name":"Row","sets":1,"reps":" "}]')$$,
  'P0001', 'exercises_required', 'blank reps are refused');
select throws_ok(
  $$select public.admin_update_workout('e1000000-0000-0000-0000-000000000001',
      'X', 'beginner', 10, 'Cardio', 'own', '[{"name":"Row","sets":99,"reps":"1"}]')$$,
  '23514', null, 'too many sets are refused');
select throws_ok(
  $$select public.admin_update_workout(gen_random_uuid(),
      'X', 'beginner', 10, 'Cardio', 'own', '[{"name":"Row","sets":1,"reps":"1"}]')$$,
  'P0001', 'not_found', 'an unknown workout is refused');

-- 9. A refused edit changes nothing, including the exercises.
select results_eq(
  $$select title, status, jsonb_array_length(exercises), exercises -> 0 ->> 'name'
      from public.admin_list_workouts() where id = 'e1000000-0000-0000-0000-000000000001'$$,
  $$values ('Old Title'::text, 'approved'::text, 2, 'Squat'::text)$$,
  'a refused edit changes nothing');

-- 10-12. A good edit replaces the details and exercises, and needs approval.
select lives_ok(
  $$select public.admin_update_workout('e1000000-0000-0000-0000-000000000001',
      '  New Title  ', 'advanced', 45, 'Cardio', 'licensed',
      '[{"name":"Row","sets":4,"reps":"2 minutes"}]')$$,
  'an administrator can edit a workout');
select results_eq(
  $$select title, level, duration_min, category, source, status
      from public.admin_list_workouts() where id = 'e1000000-0000-0000-0000-000000000001'$$,
  $$values ('New Title'::text, 'advanced'::text, 45, 'Cardio'::text, 'licensed'::text, 'pending'::text)$$,
  'the details are saved and the workout is pending again');
select is(
  (select exercises from public.admin_list_workouts() where id = 'e1000000-0000-0000-0000-000000000001'),
  '[{"name":"Row","sets":4,"reps":"2 minutes"}]'::jsonb,
  'the exercise list is replaced');

-- 13-14. Hidden from the member until approved; history shows the new name.
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.workouts where id = 'e1000000-0000-0000-0000-000000000001'),
  0, 'an edited workout is hidden from members until approved');
select results_eq(
  $$select title, duration_min from public.my_workout_history()$$,
  $$values ('New Title'::text, 30)$$,
  'history shows the new name and keeps the logged minutes');

-- 15. The edit is logged.
reset role;
select ok(exists (
  select 1 from public.audit_log
    where entity = 'workouts' and action = 'UPDATE'
      and entity_id = 'e1000000-0000-0000-0000-000000000001'),
  'the edit is logged');

select * from finish();

rollback;
