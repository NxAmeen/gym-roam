-- A workout could be logged twice. When the reply was lost on a weak connection,
-- the app said "Try again", and the second tap logged it again. That moved the
-- member's program and totals on by one too many.
--
-- The app now makes the log's id itself and sends the same one each time, as
-- check-in attempts already do. Apps without this change still work.

drop function public.log_workout(uuid);

create function public.log_workout(p_workout uuid, p_log_id uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  minutes integer;
begin
  if not public.i_have_membership() then
    raise exception 'not_member';
  end if;
  select w.duration_min into minutes
    from public.workouts w where w.id = p_workout and w.status = 'approved';
  if not found then
    raise exception 'not_found';
  end if;
  insert into public.workout_logs (id, member_id, workout_id, duration_min)
  values (coalesce(p_log_id, gen_random_uuid()), auth.uid(), p_workout, minutes)
  on conflict (id) do nothing;
end;
$$;
revoke execute on function public.log_workout(uuid, uuid) from public, anon;
grant execute on function public.log_workout(uuid, uuid) to authenticated;
