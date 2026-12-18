-- Members report a visit or membership they think is wrong. An administrator
-- answers with a note. The visit or membership itself is never changed here;
-- a real fix, such as a payout correction, uses the existing tools.
-- Reports are erased with the account (ADR-010).

create table public.record_reports (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.members (id),
  kind text not null check (kind in ('visit', 'membership')),
  check_in_id uuid references public.check_ins (id),
  subscription_id uuid references public.subscriptions (id),
  note text not null check (char_length(note) between 1 and 500),
  status text not null default 'open' check (status in ('open', 'fixed', 'not_a_mistake')),
  reply text check (reply is null or char_length(reply) between 1 and 500),
  resolved_by uuid references auth.users (id) on delete set null,
  resolved_at timestamptz,
  created_at timestamptz not null default now(),
  check ((kind = 'visit') = (check_in_id is not null)),
  check ((kind = 'membership') = (subscription_id is not null)),
  check ((status = 'open') = (resolved_at is null)),
  check ((status = 'open') = (reply is null))
);
comment on table public.record_reports is
  'A member''s report that a visit or membership is wrong, and the administrator''s answer. Reached only through functions.';

create index record_reports_member_idx on public.record_reports (member_id);
-- One open report per record.
create unique index record_reports_open_visit_idx
  on public.record_reports (check_in_id) where status = 'open';
create unique index record_reports_open_membership_idx
  on public.record_reports (subscription_id) where status = 'open';

alter table public.record_reports enable row level security;
revoke all on public.record_reports from public, anon, authenticated;

-- ------------------------------------------------------------------ members
create function public.report_record(p_kind text, p_record uuid, p_note text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  clean text := btrim(coalesce(p_note, ''));
  report uuid;
begin
  if not exists (select 1 from public.members where id = caller and deleted_at is null) then
    raise exception 'no_account';
  end if;
  if p_kind is null or p_kind not in ('visit', 'membership') then
    raise exception 'bad_kind';
  end if;
  if clean = '' then
    raise exception 'note_required';
  end if;
  if char_length(clean) > 500 then
    raise exception 'note_too_long';
  end if;

  if p_kind = 'visit' and not exists (
       select 1 from public.check_ins where id = p_record and member_id = caller)
     or p_kind = 'membership' and not exists (
       select 1 from public.subscriptions where id = p_record and member_id = caller) then
    raise exception 'record_not_found';
  end if;

  -- One member's reports are counted one at a time.
  perform pg_advisory_xact_lock(hashtext('record_reports:' || caller::text));

  if exists (
       select 1 from public.record_reports
       where status = 'open'
         and (check_in_id = p_record or subscription_id = p_record)) then
    raise exception 'already_reported';
  end if;
  if (select count(*) from public.record_reports
      where member_id = caller and status = 'open') >= 5 then
    raise exception 'too_many_open';
  end if;

  begin
    insert into public.record_reports (member_id, kind, check_in_id, subscription_id, note)
    values (
      caller,
      p_kind,
      case when p_kind = 'visit' then p_record end,
      case when p_kind = 'membership' then p_record end,
      clean)
    returning id into report;
  exception when unique_violation then
    raise exception 'already_reported';
  end;

  -- That a report was made, never what it said.
  insert into public.audit_log (actor_id, action, entity, entity_id)
  values (caller, 'record_reported', 'record_reports', report);

  return report;
end;
$$;
revoke execute on function public.report_record(text, uuid, text) from public, anon;
grant execute on function public.report_record(text, uuid, text) to authenticated;

create function public.my_reports()
returns table (
  id uuid,
  kind text,
  record_id uuid,
  note text,
  status text,
  reply text,
  created_at timestamptz,
  resolved_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select r.id, r.kind, coalesce(r.check_in_id, r.subscription_id), r.note, r.status,
         r.reply, r.created_at, r.resolved_at
  from public.record_reports r
  where r.member_id = (select auth.uid())
  order by r.created_at desc;
$$;
revoke execute on function public.my_reports() from public, anon;
grant execute on function public.my_reports() to authenticated;

-- ----------------------------------------------------------- administrators
create function public.admin_list_record_reports()
returns table (
  id uuid,
  kind text,
  status text,
  note text,
  reply text,
  created_at timestamptz,
  resolved_at timestamptz,
  member_email text,
  gym_name text,
  emirate text,
  checked_in_at timestamptz,
  plan_name text,
  period_start timestamptz,
  period_end timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select r.id, r.kind, r.status, r.note, r.reply, r.created_at, r.resolved_at,
           m.email, g.name, g.emirate, c.checked_in_at,
           p.name, s.period_start, s.period_end
    from public.record_reports r
    join public.members m on m.id = r.member_id
    left join public.check_ins c on c.id = r.check_in_id
    left join public.gym_locations g on g.id = c.gym_location_id
    left join public.subscriptions s on s.id = r.subscription_id
    left join public.plans p on p.id = s.plan_id
    order by (r.status = 'open') desc, r.created_at desc
    limit 200;
end;
$$;
revoke execute on function public.admin_list_record_reports() from public, anon;
grant execute on function public.admin_list_record_reports() to authenticated;

create function public.admin_resolve_record_report(p_report uuid, p_outcome text, p_reply text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  clean text := btrim(coalesce(p_reply, ''));
begin
  perform private.require_admin();
  if p_outcome is null or p_outcome not in ('fixed', 'not_a_mistake') then
    raise exception 'bad_outcome';
  end if;
  if clean = '' then
    raise exception 'reply_required';
  end if;
  if char_length(clean) > 500 then
    raise exception 'reply_too_long';
  end if;

  update public.record_reports
    set status = p_outcome, reply = clean, resolved_by = auth.uid(), resolved_at = now()
    where id = p_report and status = 'open';
  if not found then
    if exists (select 1 from public.record_reports where id = p_report) then
      raise exception 'already_resolved';
    end if;
    raise exception 'report_not_found';
  end if;

  insert into public.audit_log (actor_id, action, entity, entity_id)
  values (auth.uid(), 'record_report_resolved', 'record_reports', p_report);
end;
$$;
revoke execute on function public.admin_resolve_record_report(uuid, text, text) from public, anon;
grant execute on function public.admin_resolve_record_report(uuid, text, text) to authenticated;

-- ------------------------------------------------------------------- erasing
create function private.erase_record_reports()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.record_reports where member_id = old.id;
  return null;
end;
$$;
revoke execute on function private.erase_record_reports() from public, anon, authenticated;
create trigger on_auth_user_deleted_record_reports
  after delete on auth.users
  for each row
  execute function private.erase_record_reports();

-- ------------------------------------------------------- member's data copy
-- As before, with each membership and visit's id, so the app can name the
-- record a report is about.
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
               'id', s.id,
               'plan', p.name,
               'status', s.status,
               'period_start', s.period_start,
               'period_end', s.period_end,
               'price_aed', s.amount_aed) order by s.period_start desc), '[]'::jsonb)
      from public.subscriptions s
      left join public.plans p on p.id = s.plan_id
      where s.member_id = caller),
    'billing', (
      select jsonb_build_object(
               'status', b.status,
               'cancel_at_period_end', b.cancel_at_period_end,
               'current_period_end', b.current_period_end)
      from public.member_billing b
      where b.member_id = caller),
    'visits', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', c.id,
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
