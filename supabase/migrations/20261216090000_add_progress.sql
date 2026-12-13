-- Progress and streaks. Worked out from workout_logs and check_ins each time,
-- so nothing new is stored about a member.

-- p_at is the moment to answer for, so tests can use fixed dates.
-- Not callable by clients: it would answer about any member.
create function private.member_progress(p_member uuid, p_at timestamptz)
returns table (
  current_streak integer,
  longest_streak integer,
  week_workouts integer,
  week_visits integer,
  total_workouts integer,
  total_minutes integer,
  total_visits integer
)
language sql
stable
security definer
set search_path = ''
as $$
  with activity as (
    -- date_trunc starts a week on Monday.
    select 'workout' as kind, l.duration_min,
           date_trunc('week', l.completed_at at time zone 'Asia/Dubai')::date as week
    from public.workout_logs l
    where l.member_id = p_member and l.completed_at <= p_at
    union all
    select 'visit', 0,
           date_trunc('week', c.checked_in_at at time zone 'Asia/Dubai')::date
    from public.check_ins c
    where c.member_id = p_member and c.checked_in_at <= p_at
  ),
  this_week as (
    select date_trunc('week', p_at at time zone 'Asia/Dubai')::date as week
  ),
  -- Weeks in a row share the same "week minus position" date.
  numbered as (
    select w.week, w.week - 7 * (row_number() over (order by w.week))::integer as run
    from (select distinct week from activity) w
  ),
  runs as (
    select count(*)::integer as weeks, max(week) as last_week from numbered group by run
  )
  select
    -- The current week is not over, so last week is enough to keep a streak.
    coalesce((select r.weeks from runs r, this_week t where r.last_week >= t.week - 7), 0),
    coalesce((select max(r.weeks) from runs r), 0),
    (count(*) filter (where a.kind = 'workout' and a.week = (select week from this_week)))::integer,
    (count(*) filter (where a.kind = 'visit' and a.week = (select week from this_week)))::integer,
    (count(*) filter (where a.kind = 'workout'))::integer,
    coalesce(sum(a.duration_min), 0)::integer,
    (count(*) filter (where a.kind = 'visit'))::integer
  from activity a;
$$;
revoke execute on function private.member_progress(uuid, timestamptz) from public, anon, authenticated;

-- Only ever answers about the caller. Like history, it stays readable after a
-- membership ends.
create function public.my_progress()
returns table (
  current_streak integer,
  longest_streak integer,
  week_workouts integer,
  week_visits integer,
  total_workouts integer,
  total_minutes integer,
  total_visits integer
)
language sql
stable
security definer
set search_path = ''
as $$
  select * from private.member_progress((select auth.uid()), now());
$$;
revoke execute on function public.my_progress() from public, anon;
grant execute on function public.my_progress() to authenticated;
