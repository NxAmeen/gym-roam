-- Training programs: weeks of existing workouts. Administrators build and
-- approve them. Active members see a program only while it is approved and
-- every workout in it is approved. A member follows one program at a time.
-- Progress is worked out from workout_logs each time it is asked for, so
-- nothing new is stored about how far a member has got.

create table public.programs (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  level text not null check (level in ('beginner', 'intermediate', 'advanced')),
  weeks integer not null check (weeks between 1 and 12),
  status text not null default 'pending' check (status in ('pending', 'approved', 'hidden')),
  source text not null check (source in ('own', 'licensed', 'trainer')),
  created_at timestamptz not null default now()
);

create table public.program_workouts (
  id uuid primary key default gen_random_uuid(),
  program_id uuid not null references public.programs (id) on delete cascade,
  week integer not null check (week between 1 and 12),
  position integer not null check (position between 1 and 7),
  workout_id uuid not null references public.workouts (id) on delete restrict,
  unique (program_id, week, position)
);

-- Health-related personal data: reached only through functions that answer
-- about the caller.
create table public.program_enrolments (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.members (id) on delete cascade,
  program_id uuid not null references public.programs (id) on delete restrict,
  started_at timestamptz not null default now(),
  ended_at timestamptz,
  check (ended_at is null or ended_at >= started_at)
);
-- One program at a time.
create unique index program_enrolments_one_open_idx
  on public.program_enrolments (member_id) where ended_at is null;
create index program_enrolments_member_idx
  on public.program_enrolments (member_id, started_at desc);

create trigger programs_audit
  after insert or update or delete on public.programs
  for each row execute function private.write_audit_row();
create trigger program_workouts_audit
  after insert or update or delete on public.program_workouts
  for each row execute function private.write_audit_row();

-- True when every workout in the program is approved. Says nothing about
-- members, so it is safe to use in a policy.
create function public.program_is_ready(p_program uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select not exists (
    select 1
    from public.program_workouts pw
    join public.workouts w on w.id = pw.workout_id
    where pw.program_id = p_program and w.status <> 'approved'
  );
$$;

alter table public.programs enable row level security;
revoke all on public.programs from anon, authenticated;
grant select (id, title, level, weeks, status) on public.programs to authenticated;
create policy programs_select_ready on public.programs
  for select to authenticated
  using (
    status = 'approved'
    and (select public.i_have_membership())
    and public.program_is_ready(id)
  );

alter table public.program_workouts enable row level security;
revoke all on public.program_workouts from anon, authenticated;
grant select (program_id, week, position, workout_id) on public.program_workouts to authenticated;
-- The inner query goes through the programs policy, so the same rule applies.
create policy program_workouts_select_visible on public.program_workouts
  for select to authenticated
  using (exists (select 1 from public.programs p where p.id = program_id));

alter table public.program_enrolments enable row level security;
revoke all on public.program_enrolments from anon, authenticated;

-- ------------------------------------------------------------- administrators
-- p_weeks is a list of weeks, each a list of workout ids in the order to do
-- them: [["id", "id"], ["id"]]. 1 to 12 weeks, 1 to 7 workouts a week.
create function private.check_program_weeks(p_weeks jsonb)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if jsonb_typeof(p_weeks) is distinct from 'array'
     or jsonb_array_length(p_weeks) not between 1 and 12
     or exists (
       select 1 from jsonb_array_elements(p_weeks) as w(week)
       where jsonb_typeof(w.week) is distinct from 'array'
          or jsonb_array_length(w.week) not between 1 and 7) then
    raise exception 'weeks_required';
  end if;
  if exists (
    select 1
    from jsonb_array_elements(p_weeks) as w(week),
         jsonb_array_elements(w.week) as x(item)
    where jsonb_typeof(x.item) is distinct from 'string'
       or (x.item #>> '{}') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or not exists (
         select 1 from public.workouts wo where wo.id = (x.item #>> '{}')::uuid)) then
    raise exception 'workout_not_found';
  end if;
end;
$$;

-- Replaces the program's workouts. Call check_program_weeks first.
create function private.save_program_weeks(p_program uuid, p_weeks jsonb)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.program_workouts pw where pw.program_id = p_program;
  insert into public.program_workouts (program_id, week, position, workout_id)
  select p_program, w.week_no, x.position, (x.item #>> '{}')::uuid
  from jsonb_array_elements(p_weeks) with ordinality as w(week, week_no),
       jsonb_array_elements(w.week) with ordinality as x(item, position);
$$;

revoke execute on function
  private.check_program_weeks(jsonb),
  private.save_program_weeks(uuid, jsonb)
from public, anon, authenticated;

create function public.admin_list_programs()
returns table (
  id uuid,
  title text,
  level text,
  weeks integer,
  status text,
  source text,
  workouts jsonb,
  waiting_on text[]
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select p.id, p.title, p.level, p.weeks, p.status, p.source,
           coalesce(
             (select jsonb_agg(
                jsonb_build_object(
                  'week', pw.week, 'position', pw.position,
                  'workout_id', pw.workout_id, 'title', w.title, 'status', w.status)
                order by pw.week, pw.position)
              from public.program_workouts pw
              join public.workouts w on w.id = pw.workout_id
              where pw.program_id = p.id),
             '[]'::jsonb),
           -- The workouts that must be approved before the program can be.
           coalesce(
             (select array_agg(distinct w.title order by w.title)
              from public.program_workouts pw
              join public.workouts w on w.id = pw.workout_id
              where pw.program_id = p.id and w.status <> 'approved'),
             '{}'::text[])
    from public.programs p
    order by p.title;
end;
$$;

create function public.admin_add_program(p_title text, p_level text, p_source text, p_weeks jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  clean_title text := nullif(left(btrim(p_title), 100), '');
  new_id uuid;
begin
  perform private.require_admin();
  if clean_title is null then
    raise exception 'name_required';
  end if;
  perform private.check_program_weeks(p_weeks);

  insert into public.programs (title, level, weeks, source)
  values (clean_title, p_level, jsonb_array_length(p_weeks), p_source)
  returning programs.id into new_id;
  perform private.save_program_weeks(new_id, p_weeks);
  return new_id;
end;
$$;

-- Takes the same values as admin_add_program. An edited program goes back to
-- pending until it is approved again. Members following it see their
-- progress worked out against the new weeks.
create function public.admin_update_program(
  p_program uuid, p_title text, p_level text, p_source text, p_weeks jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  clean_title text := nullif(left(btrim(p_title), 100), '');
begin
  perform private.require_admin();
  if clean_title is null then
    raise exception 'name_required';
  end if;
  perform private.check_program_weeks(p_weeks);

  -- The row update comes first: it locks the program while its weeks change.
  update public.programs p
    set title = clean_title,
        level = p_level,
        source = p_source,
        weeks = jsonb_array_length(p_weeks),
        status = 'pending'
    where p.id = p_program;
  if not found then
    raise exception 'not_found';
  end if;
  perform private.save_program_weeks(p_program, p_weeks);
end;
$$;

create function public.admin_set_program_status(p_program uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  if p_status = 'approved' and not public.program_is_ready(p_program) then
    raise exception 'workouts_not_approved';
  end if;
  update public.programs p set status = p_status where p.id = p_program;
  if not found then
    raise exception 'not_found';
  end if;
end;
$$;

-- ------------------------------------------------------------------- members
-- Starting a program ends the one before it.
create function public.start_program(p_program uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.i_have_membership() then
    raise exception 'not_member';
  end if;
  if not exists (
    select 1 from public.programs p
    where p.id = p_program and p.status = 'approved' and public.program_is_ready(p.id)) then
    raise exception 'not_found';
  end if;
  update public.program_enrolments e
    set ended_at = now()
    where e.member_id = auth.uid() and e.ended_at is null;
  insert into public.program_enrolments (member_id, program_id)
  values (auth.uid(), p_program);
end;
$$;

-- Needs no membership: a member can always stop.
create function public.stop_program()
returns void
language sql
security definer
set search_path = ''
as $$
  update public.program_enrolments e
    set ended_at = now()
    where e.member_id = (select auth.uid()) and e.ended_at is null;
$$;

-- The caller's current program and how far they have got. Each workout in the
-- plan, in order, is done by the first log of that workout after the one
-- before it was done (or after the start). Like history, it stays readable
-- after a membership ends. "available" is false while the program is not
-- approved or waits on a workout.
create function public.my_program()
returns table (
  program_id uuid,
  title text,
  level text,
  weeks integer,
  started_at timestamptz,
  done integer,
  total integer,
  next_week integer,
  next_position integer,
  next_workout_id uuid,
  next_title text,
  available boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  enrolment record;
  slot record;
  done_until timestamptz;
  done_at timestamptz;
  done_count integer := 0;
  slot_count integer := 0;
  found_next boolean := false;
  next_week_no integer;
  next_position_no integer;
  next_workout uuid;
  next_workout_title text;
begin
  select e.program_id, e.started_at, p.title, p.level, p.weeks, p.status
    into enrolment
    from public.program_enrolments e
    join public.programs p on p.id = e.program_id
    where e.member_id = caller and e.ended_at is null;
  if not found then
    return;
  end if;

  done_until := enrolment.started_at;
  for slot in
    select pw.week, pw.position, pw.workout_id, w.title
    from public.program_workouts pw
    join public.workouts w on w.id = pw.workout_id
    where pw.program_id = enrolment.program_id
    order by pw.week, pw.position
  loop
    slot_count := slot_count + 1;
    if not found_next then
      select min(l.completed_at) into done_at
        from public.workout_logs l
        where l.member_id = caller
          and l.workout_id = slot.workout_id
          and l.completed_at > done_until;
      if done_at is null then
        found_next := true;
        next_week_no := slot.week;
        next_position_no := slot.position;
        next_workout := slot.workout_id;
        next_workout_title := slot.title;
      else
        done_until := done_at;
        done_count := done_count + 1;
      end if;
    end if;
  end loop;

  return query select
    enrolment.program_id, enrolment.title, enrolment.level, enrolment.weeks,
    enrolment.started_at, done_count, slot_count,
    next_week_no, next_position_no, next_workout, next_workout_title,
    enrolment.status = 'approved' and public.program_is_ready(enrolment.program_id);
end;
$$;

-- The program record is erased with the account, like workout history.
create function private.erase_program_record()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.program_enrolments where member_id = old.id;
  return null;
end;
$$;
revoke execute on function private.erase_program_record() from public, anon, authenticated;
create trigger on_auth_user_deleted_programs
  after delete on auth.users
  for each row
  execute function private.erase_program_record();

-- ------------------------------------------------------- member's data copy
-- As before, with the programs the member followed added.
create or replace function public.my_data()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  profile jsonb;
begin
  -- An erased account may still hold a sign-in for a while. It gets nothing.
  select jsonb_build_object(
           'full_name', m.full_name,
           'email', m.email,
           'phone', m.phone,
           'emirate_of_residence', m.emirate_of_residence,
           'consent_version', m.consent_version,
           'consented_at', m.consented_at,
           'created_at', m.created_at,
           'deletion_requested_at', m.deletion_requested_at)
    into profile
    from public.members m
    where m.id = caller and m.deleted_at is null;
  if profile is null then
    raise exception 'no_account';
  end if;

  -- That a copy was given, never what was in it.
  insert into public.audit_log (actor_id, action, entity, entity_id)
  values (caller, 'data_copy', 'members', caller);

  return jsonb_build_object(
    'generated_at', now(),
    'profile', profile,
    'memberships', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'plan', p.name,
               'status', s.status,
               'period_start', s.period_start,
               'period_end', s.period_end,
               'price_aed', s.amount_aed) order by s.period_start desc), '[]'::jsonb)
      from public.subscriptions s
      left join public.plans p on p.id = s.plan_id
      where s.member_id = caller),
    'visits', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'gym', g.name,
               'emirate', g.emirate,
               'checked_in_at', c.checked_in_at,
               'method', c.verification_method) order by c.checked_in_at desc), '[]'::jsonb)
      from public.check_ins c
      join public.gym_locations g on g.id = c.gym_location_id
      where c.member_id = caller),
    'workouts', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'title', w.title,
               'completed_at', l.completed_at,
               'duration_min', l.duration_min) order by l.completed_at desc), '[]'::jsonb)
      from public.workout_logs l
      join public.workouts w on w.id = l.workout_id
      where l.member_id = caller),
    'programs', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'title', p.title,
               'started_at', e.started_at,
               'ended_at', e.ended_at) order by e.started_at desc), '[]'::jsonb)
      from public.program_enrolments e
      join public.programs p on p.id = e.program_id
      where e.member_id = caller));
end;
$$;

revoke execute on function
  public.program_is_ready(uuid),
  public.admin_list_programs(),
  public.admin_add_program(text, text, text, jsonb),
  public.admin_update_program(uuid, text, text, text, jsonb),
  public.admin_set_program_status(uuid, text),
  public.start_program(uuid),
  public.stop_program(),
  public.my_program()
from public, anon;

grant execute on function
  public.program_is_ready(uuid),
  public.admin_list_programs(),
  public.admin_add_program(text, text, text, jsonb),
  public.admin_update_program(uuid, text, text, text, jsonb),
  public.admin_set_program_status(uuid, text),
  public.start_program(uuid),
  public.stop_program(),
  public.my_program()
to authenticated;
