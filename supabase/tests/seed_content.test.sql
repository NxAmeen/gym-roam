-- The starter workouts and program in supabase/seed.sql. They have not been
-- checked by a fitness professional yet, so none may load approved: members
-- see nothing until an administrator approves each one after the check.

begin;

select plan(9);

select is((select count(*)::int from public.workouts where id::text like 'e0000000-0000-0000-0000-00000000000_'),
  9, 'the seed loads nine starter workouts');

select is((select count(*)::int from public.workouts where status = 'approved')
          + (select count(*)::int from public.programs where status = 'approved'),
  0, 'no seed workout or program loads approved');

select is((select count(*)::int from public.workouts where title ilike '%sample%'),
  0, 'the old "Sample" workouts are gone');

select is((select count(*)::int from public.workouts where source <> 'own')
          + (select count(*)::int from public.programs where source <> 'own'),
  0, 'every seed item records its source as own');

select is((select count(*)::int from public.workouts w
           where not exists (select 1 from public.workout_exercises e where e.workout_id = w.id)),
  0, 'every workout has exercises');

select is((select count(*)::int from public.workouts w
           where (select max(position) from public.workout_exercises e where e.workout_id = w.id)
              <> (select count(*) from public.workout_exercises e where e.workout_id = w.id)),
  0, 'exercises are numbered 1, 2, 3 with no gaps');

select is((select title || '/' || level || '/' || weeks || '/' || status from public.programs
           where id = 'e1000000-0000-0000-0000-000000000001'),
  'Beginner 4-week start/beginner/4/pending', 'the seed loads the beginner 4-week program, pending');

select is((select string_agg(week || ':' || n, ' ' order by week) from (
             select week, count(*) as n from public.program_workouts
             where program_id = 'e1000000-0000-0000-0000-000000000001' group by week) weeks),
  '1:3 2:3 3:3 4:3', 'the program has three workouts in each of its four weeks');

select is((select count(*)::int from public.program_workouts pw join public.workouts w on w.id = pw.workout_id
           where pw.program_id = 'e1000000-0000-0000-0000-000000000001' and w.level <> 'beginner'),
  0, 'the beginner program uses only beginner workouts');

select * from finish();

rollback;
