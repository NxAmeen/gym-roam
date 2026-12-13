-- A member's progress: weeks in a row with a workout or a verified gym visit,
-- and totals. Weeks run Monday to Sunday, UAE time. Uses made-up rows only.
-- Everything is rolled back.

begin;

select plan(16);

-- A: nothing yet. B: three weeks over the new year. C: a gap. D: either side
-- of midnight on Sunday. E: this week and last week, for the real clock.
insert into auth.users (id, email) values
  ('f5000000-0000-0000-0000-00000000000a', 'pr-a@example.test'),
  ('f5000000-0000-0000-0000-00000000000b', 'pr-b@example.test'),
  ('f5000000-0000-0000-0000-00000000000c', 'pr-c@example.test'),
  ('f5000000-0000-0000-0000-00000000000d', 'pr-d@example.test'),
  ('f5000000-0000-0000-0000-00000000000e', 'pr-e@example.test');

insert into public.partners (id, legal_name, status) values
  ('f5100000-0000-0000-0000-000000000001', 'Progress Test Partner', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('f5200000-0000-0000-0000-000000000001', 'f5100000-0000-0000-0000-000000000001', 'Progress Test Branch', 'Dubai', '1 Test Street', 'approved');
insert into public.workouts (id, title, level, duration_min, category, status, source) values
  ('f5300000-0000-0000-0000-000000000001', 'Progress Test Workout', 'beginner', 20, 'Strength', 'approved', 'own');

insert into public.check_ins (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id)
select v.member_id::uuid, 'f5200000-0000-0000-0000-000000000001', v.at::timestamptz, 'qr',
       'f5000000-0000-0000-0000-0000000000ff', gen_random_uuid()
from (values
  ('f5000000-0000-0000-0000-00000000000b', '2025-12-16 10:00+04'),
  ('f5000000-0000-0000-0000-00000000000b', '2025-12-30 18:00+04'),
  ('f5000000-0000-0000-0000-00000000000c', '2025-11-04 10:00+04'),
  ('f5000000-0000-0000-0000-00000000000c', '2026-01-06 18:00+04'),
  ('f5000000-0000-0000-0000-00000000000d', '2026-01-04 23:59+04')
) as v(member_id, at);

insert into public.workout_logs (member_id, workout_id, completed_at, duration_min)
select v.member_id::uuid, 'f5300000-0000-0000-0000-000000000001', v.at::timestamptz, v.minutes
from (values
  ('f5000000-0000-0000-0000-00000000000b', '2025-12-24 10:00+04', 20),
  ('f5000000-0000-0000-0000-00000000000b', '2025-12-30 10:00+04', 30),
  ('f5000000-0000-0000-0000-00000000000c', '2025-11-12 10:00+04', 15),
  ('f5000000-0000-0000-0000-00000000000c', '2026-01-05 10:00+04', 25),
  ('f5000000-0000-0000-0000-00000000000c', '2026-01-06 10:00+04', 40),
  ('f5000000-0000-0000-0000-00000000000d', '2026-01-05 00:00+04', 20)
) as v(member_id, at, minutes);
insert into public.workout_logs (member_id, workout_id, completed_at, duration_min) values
  ('f5000000-0000-0000-0000-00000000000e', 'f5300000-0000-0000-0000-000000000001', now(), 20),
  ('f5000000-0000-0000-0000-00000000000e', 'f5300000-0000-0000-0000-000000000001', now() - interval '7 days', 20);

-- 1-4. Who may call what. Nobody can ask about another member.
select ok(not has_function_privilege('anon', 'public.my_progress()', 'execute'),
  'anon cannot read progress');
select ok(has_function_privilege('authenticated', 'public.my_progress()', 'execute'),
  'a signed-in person can read their progress');
select ok(not has_function_privilege('authenticated', 'private.member_progress(uuid, timestamptz)', 'execute'),
  'a signed-in person cannot ask about a chosen member');
select ok(not has_function_privilege('anon', 'private.member_progress(uuid, timestamptz)', 'execute'),
  'anon cannot ask about a chosen member');

-- 5. No activity. Wednesday 7 January 2026 is the fixed "now" below.
select results_eq(
  $$select * from private.member_progress('f5000000-0000-0000-0000-00000000000a', '2026-01-07 12:00+04')$$,
  $$values (0, 0, 0, 0, 0, 0, 0)$$,
  'no activity gives zeros');

-- 6-9. Three weeks over the new year, with nothing yet this week.
select results_eq(
  $$select current_streak, longest_streak from private.member_progress('f5000000-0000-0000-0000-00000000000b', '2026-01-07 12:00+04')$$,
  $$values (3, 3)$$,
  'visits and workouts both count, and the streak crosses the new year');
select results_eq(
  $$select current_streak, longest_streak from private.member_progress('f5000000-0000-0000-0000-00000000000b', '2026-01-11 23:59+04')$$,
  $$values (3, 3)$$,
  'the streak holds until the end of Sunday');
select results_eq(
  $$select current_streak, longest_streak from private.member_progress('f5000000-0000-0000-0000-00000000000b', '2026-01-12 00:00+04')$$,
  $$values (0, 3)$$,
  'a whole missed week ends it, and the longest streak stays');
select results_eq(
  $$select week_workouts, week_visits, total_workouts, total_minutes, total_visits
    from private.member_progress('f5000000-0000-0000-0000-00000000000b', '2026-01-07 12:00+04')$$,
  $$values (0, 0, 2, 50, 2)$$,
  'totals cover all time and this week is empty');

-- 10-11. A gap, and several activities in one week.
select results_eq(
  $$select current_streak, longest_streak from private.member_progress('f5000000-0000-0000-0000-00000000000c', '2026-01-07 12:00+04')$$,
  $$values (1, 2)$$,
  'a gap starts again, and one week counts once');
select results_eq(
  $$select week_workouts, week_visits, total_workouts, total_minutes, total_visits
    from private.member_progress('f5000000-0000-0000-0000-00000000000c', '2026-01-07 12:00+04')$$,
  $$values (2, 1, 3, 80, 2)$$,
  'every activity counts in the figures');

-- 12. Sunday 23:59 and Monday 00:00 in the UAE are the same day in UTC.
select results_eq(
  $$select current_streak, week_workouts, week_visits
    from private.member_progress('f5000000-0000-0000-0000-00000000000d', '2026-01-07 12:00+04')$$,
  $$values (2, 1, 0)$$,
  'weeks change at midnight on Sunday, UAE time');

-- 13-16. The member's own call. None of these people has a membership.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"f5000000-0000-0000-0000-00000000000e","role":"authenticated"}', true);
select results_eq(
  $$select current_streak, longest_streak, week_workouts, total_workouts, total_minutes from public.my_progress()$$,
  $$values (2, 2, 1, 2, 40)$$,
  'a member reads their own progress, also without a membership');

select set_config('request.jwt.claims', '{"sub":"f5000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select results_eq(
  $$select * from public.my_progress()$$,
  $$values (0, 0, 0, 0, 0, 0, 0)$$,
  'another member''s activity is never included');
select throws_ok(
  $$select * from private.member_progress('f5000000-0000-0000-0000-00000000000e', now())$$,
  '42501', null, 'the inner function is refused');

select set_config('request.jwt.claims', '{"role":"authenticated"}', true);
select results_eq(
  $$select * from public.my_progress()$$,
  $$values (0, 0, 0, 0, 0, 0, 0)$$,
  'a session without a person gets zeros');

select * from finish();
rollback;
