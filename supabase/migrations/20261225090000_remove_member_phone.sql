-- Remove the member phone number. Nothing ever asked for it: the app has no
-- field for it, only the member's own direct write could fill it, and it was
-- only shown back in the data copy. Personal data is collected only for a
-- feature that needs it (CLAUDE.md, section 6). If a feature needs a phone
-- number later, it comes back with a stated reason.
--
-- The two functions that mentioned the column are replaced first.

CREATE OR REPLACE FUNCTION private.erase_member()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
begin
  update public.members
    set full_name = null,
        email = null,
        emirate_of_residence = null,
        deleted_at = now()
    where id = old.id and deleted_at is null;
  if found then
    insert into public.audit_log (actor_id, action, entity, entity_id)
    values (auth.uid(), 'account_deleted', 'members', old.id);
  end if;

  update public.subscriptions
    set status = 'lapsed'
    where member_id = old.id and status = 'active';
  delete from public.access_tokens where member_id = old.id;

  -- The login system's own log: keep the entries, remove who it was.
  update auth.audit_log_entries
    set payload = (payload::jsonb - 'actor_username' - 'actor_name' - 'traits')::json,
        ip_address = case when payload ->> 'actor_id' = old.id::text then '' else ip_address end
    where payload ->> 'actor_id' = old.id::text
       or payload -> 'traits' ->> 'user_id' = old.id::text;

  return null;
end;
$$;

CREATE OR REPLACE FUNCTION public.my_data()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  caller uuid := auth.uid();
  profile jsonb;
begin
  -- An erased account may still hold a sign-in for a while. It gets nothing.
  select jsonb_build_object(
           'full_name', m.full_name,
           'email', m.email,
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

alter table public.members drop column phone;
