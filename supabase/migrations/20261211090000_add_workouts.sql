-- Workouts. Active members read approved ones and log what they did.
-- Only administrators add, approve or hide them.

create table public.workouts (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  level text not null check (level in ('beginner', 'intermediate', 'advanced')),
  duration_min integer not null check (duration_min between 1 and 240),
  category text not null,
  status text not null default 'pending' check (status in ('pending', 'approved', 'hidden')),
  source text not null check (source in ('own', 'licensed', 'trainer')),
  created_at timestamptz not null default now()
);

create table public.workout_exercises (
  id uuid primary key default gen_random_uuid(),
  workout_id uuid not null references public.workouts (id) on delete cascade,
  position integer not null check (position > 0),
  name text not null,
  sets integer not null check (sets between 1 and 20),
  -- Text, so it can say "10" or "30 seconds".
  reps text not null,
  unique (workout_id, position)
);

-- Health-related personal data: a member sees only their own.
create table public.workout_logs (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.members (id) on delete cascade,
  workout_id uuid not null references public.workouts (id) on delete restrict,
  completed_at timestamptz not null default now(),
  duration_min integer not null check (duration_min between 1 and 240)
);
create index workout_logs_member_idx on public.workout_logs (member_id, completed_at desc);

create trigger workouts_audit
  after insert or update or delete on public.workouts
  for each row execute function private.write_audit_row();

-- The same rule as check-in uses: active status and inside the period.
-- Only ever answers about the caller.
create function public.i_have_membership()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.subscriptions
    where member_id = (select auth.uid())
      and status = 'active'
      and now() >= period_start
      and now() < period_end
  );
$$;

alter table public.workouts enable row level security;
revoke all on public.workouts from anon, authenticated;
grant select (id, title, level, duration_min, category, status) on public.workouts to authenticated;
create policy workouts_select_approved on public.workouts
  for select to authenticated
  using (status = 'approved' and (select public.i_have_membership()));

alter table public.workout_exercises enable row level security;
revoke all on public.workout_exercises from anon, authenticated;
grant select (workout_id, position, name, sets, reps) on public.workout_exercises to authenticated;
-- The inner query goes through the workouts policy, so the same rule applies.
create policy workout_exercises_select_visible on public.workout_exercises
  for select to authenticated
  using (exists (select 1 from public.workouts w where w.id = workout_id));

alter table public.workout_logs enable row level security;
revoke all on public.workout_logs from anon, authenticated;
grant select (id, member_id, workout_id, completed_at, duration_min) on public.workout_logs to authenticated;
create policy workout_logs_select_own on public.workout_logs
  for select to authenticated
  using (member_id = (select auth.uid()));

-- ------------------------------------------------------------------- members
-- The server sets who, when and how long, so a client cannot invent them.
create function public.log_workout(p_workout uuid)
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
  insert into public.workout_logs (member_id, workout_id, duration_min)
  values (auth.uid(), p_workout, minutes);
end;
$$;

-- History stays readable after a membership ends, including the titles.
create function public.my_workout_history()
returns table (id uuid, workout_id uuid, title text, completed_at timestamptz, duration_min integer)
language sql
stable
security definer
set search_path = ''
as $$
  select l.id, l.workout_id, w.title, l.completed_at, l.duration_min
  from public.workout_logs l
  join public.workouts w on w.id = l.workout_id
  where l.member_id = (select auth.uid())
  order by l.completed_at desc;
$$;

-- Workout history is erased with the account.
create function private.erase_workout_history()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.workout_logs where member_id = old.id;
  return null;
end;
$$;
revoke execute on function private.erase_workout_history() from public, anon, authenticated;
create trigger on_auth_user_deleted_workouts
  after delete on auth.users
  for each row
  execute function private.erase_workout_history();

-- ------------------------------------------------------------- administrators
create function public.admin_list_workouts()
returns table (
  id uuid,
  title text,
  level text,
  duration_min integer,
  category text,
  status text,
  source text,
  exercises jsonb
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select w.id, w.title, w.level, w.duration_min, w.category, w.status, w.source,
           coalesce(
             (select jsonb_agg(
                jsonb_build_object('name', e.name, 'sets', e.sets, 'reps', e.reps)
                order by e.position)
              from public.workout_exercises e where e.workout_id = w.id),
             '[]'::jsonb)
    from public.workouts w
    order by w.title;
end;
$$;

-- p_exercises is a list of {"name", "sets", "reps"} in the order to do them.
create function public.admin_add_workout(
  p_title text, p_level text, p_duration integer, p_category text, p_source text, p_exercises jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  clean_title text := nullif(left(btrim(p_title), 100), '');
  clean_category text := nullif(left(btrim(p_category), 50), '');
  new_id uuid;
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

  insert into public.workouts (title, level, duration_min, category, source)
  values (clean_title, p_level, p_duration, clean_category, p_source)
  returning workouts.id into new_id;

  insert into public.workout_exercises (workout_id, position, name, sets, reps)
  select new_id,
         x.position,
         left(btrim(x.item ->> 'name'), 100),
         (x.item ->> 'sets')::integer,
         left(btrim(x.item ->> 'reps'), 30)
  from jsonb_array_elements(p_exercises) with ordinality as x(item, position);

  return new_id;
end;
$$;

create function public.admin_set_workout_status(p_workout uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  update public.workouts w set status = p_status where w.id = p_workout;
  if not found then
    raise exception 'not_found';
  end if;
end;
$$;

revoke execute on function
  public.i_have_membership(),
  public.log_workout(uuid),
  public.my_workout_history(),
  public.admin_list_workouts(),
  public.admin_add_workout(text, text, integer, text, text, jsonb),
  public.admin_set_workout_status(uuid, text)
from public, anon;

grant execute on function
  public.i_have_membership(),
  public.log_workout(uuid),
  public.my_workout_history(),
  public.admin_list_workouts(),
  public.admin_add_workout(text, text, integer, text, text, jsonb),
  public.admin_set_workout_status(uuid, text)
to authenticated;
