-- A member's copy of their own data, for the right of access: profile and
-- consent record, membership periods, visits and workout history. Code hashes,
-- the audit log and how a fee was split between gyms are not included.
-- Legal requirements for the contents and format are not yet confirmed.

create function public.my_data()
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
      where l.member_id = caller));
end;
$$;

revoke execute on function public.my_data() from public, anon;
grant execute on function public.my_data() to authenticated;
