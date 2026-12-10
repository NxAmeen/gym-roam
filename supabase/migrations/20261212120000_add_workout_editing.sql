-- Administrators can edit a saved workout. Members see only approved workouts,
-- so an edited one goes back to pending until it is approved again.

-- Takes the same values as admin_add_workout. The exercise list is replaced.
create function public.admin_update_workout(
  p_workout uuid, p_title text, p_level text, p_duration integer,
  p_category text, p_source text, p_exercises jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  clean_title text := nullif(left(btrim(p_title), 100), '');
  clean_category text := nullif(left(btrim(p_category), 50), '');
begin
  perform private.require_admin();
  if clean_title is null or clean_category is null then
    raise exception 'name_required';
  end if;
  if jsonb_typeof(p_exercises) is distinct from 'array' then
    raise exception 'exercises_required';
  end if;
  if jsonb_array_length(p_exercises) not between 1 and 30
     or exists (
       select 1 from jsonb_array_elements(p_exercises) as x(item)
       where nullif(btrim(x.item ->> 'name'), '') is null
          or nullif(btrim(x.item ->> 'reps'), '') is null) then
    raise exception 'exercises_required';
  end if;

  -- The row update comes first: it locks the workout while its list changes.
  update public.workouts w
    set title = clean_title,
        level = p_level,
        duration_min = p_duration,
        category = clean_category,
        source = p_source,
        status = 'pending'
    where w.id = p_workout;
  if not found then
    raise exception 'not_found';
  end if;

  delete from public.workout_exercises e where e.workout_id = p_workout;
  insert into public.workout_exercises (workout_id, position, name, sets, reps)
  select p_workout,
         x.position,
         left(btrim(x.item ->> 'name'), 100),
         (x.item ->> 'sets')::integer,
         left(btrim(x.item ->> 'reps'), 30)
  from jsonb_array_elements(p_exercises) with ordinality as x(item, position);
end;
$$;

revoke execute on function
  public.admin_update_workout(uuid, text, text, integer, text, text, jsonb)
from public, anon;

grant execute on function
  public.admin_update_workout(uuid, text, text, integer, text, text, jsonb)
to authenticated;
