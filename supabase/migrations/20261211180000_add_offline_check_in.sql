-- Offline check-in. A gym desk without a connection saves a member's code and
-- lets them in. When the connection is back, the desk sends each saved code
-- with the time it saw it. The server checks the code as it was at that time.
-- Valid codes become normal visits, marked with the save's id. Codes that fail
-- are listed for administrators and never counted as visits.

-- One id per save, made by the desk, so a resend never counts twice.
alter table public.check_ins add column offline_id uuid unique;

-- Saves that failed the check. No member and no code is kept here.
create table public.offline_rejections (
  id uuid primary key default gen_random_uuid(),
  offline_id uuid not null unique,
  gym_location_id uuid not null references public.gym_locations (id) on delete restrict,
  staff_id uuid not null,
  seen_at timestamptz not null,
  reason text not null check (reason in (
    'invalid_code', 'expired', 'already_used', 'too_old',
    'no_active_subscription', 'own_code', 'location_unavailable')),
  created_at timestamptz not null default now()
);
create index offline_rejections_staff_idx on public.offline_rejections (staff_id, created_at);
alter table public.offline_rejections enable row level security;
revoke all on public.offline_rejections from anon, authenticated;

-- Like has_active_subscription, but at a given moment. A subscription that was
-- later marked lapsed (for example by account deletion) does not count.
create function private.had_active_subscription(target uuid, at_time timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.subscriptions
    where member_id = target
      and status = 'active'
      and at_time >= period_start
      and at_time < period_end
  );
$$;
revoke execute on function private.had_active_subscription(uuid, timestamptz) from public, anon, authenticated;

-- p_seen_at and p_sent_at both come from the desk phone's clock. Only the gap
-- between them is used, so a phone clock that is wrong does not matter.
-- Returns 'admitted', a reason the save was flagged, or two answers that store
-- nothing: 'not_staff' and 'too_many_attempts' (try again later).
create function public.redeem_offline_code(
  p_offline_id uuid,
  p_code text,
  p_location uuid,
  p_method text,
  p_seen_at timestamptz,
  p_sent_at timestamptz
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  clean_code text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  age interval;
  seen timestamptz;
  token record;
  outcome text;
begin
  if caller is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;
  if p_method is null or p_method not in ('qr', 'short_code') then
    raise exception 'invalid_method' using errcode = '22023';
  end if;
  if p_offline_id is null or p_seen_at is null or p_sent_at is null or p_seen_at > p_sent_at then
    raise exception 'invalid_time' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.gym_staff s
    where s.user_id = caller and s.gym_location_id = p_location
  ) then
    return 'not_staff';
  end if;

  -- One save at a time per staff account, so resends and the limit cannot race.
  perform pg_advisory_xact_lock(hashtext(caller::text));

  -- A resend gets the first answer.
  if exists (select 1 from public.check_ins c where c.offline_id = p_offline_id and c.verified_by = caller) then
    return 'admitted';
  end if;
  select r.reason into outcome
    from public.offline_rejections r where r.offline_id = p_offline_id and r.staff_id = caller;
  if outcome is not null then
    return outcome;
  end if;
  if exists (select 1 from public.check_ins c where c.offline_id = p_offline_id)
     or exists (select 1 from public.offline_rejections r where r.offline_id = p_offline_id) then
    raise exception 'duplicate_id';
  end if;

  -- Saved codes can be tried against a whole day of codes, so wrong ones are
  -- limited per staff account.
  if (
    select count(*) from public.offline_rejections r
    where r.staff_id = caller and r.reason = 'invalid_code'
      and r.created_at > now() - interval '1 hour'
  ) >= 10 then
    return 'too_many_attempts';
  end if;

  age := p_sent_at - p_seen_at;
  seen := now() - age;

  if age > interval '24 hours' then
    outcome := 'too_old';
  elsif not exists (
    select 1 from public.gym_locations l
    join public.partners p on p.id = l.partner_id
    where l.id = p_location and l.status = 'approved' and p.status = 'active'
  ) then
    outcome := 'location_unavailable';
  else
    -- Lock the token row, so a desk online and a desk sending saves cannot both use it.
    select t.id, t.member_id, t.issued_at, t.used_at, t.expires_at into token
    from public.access_tokens t
    where t.token_hash = encode(sha256(convert_to(clean_code, 'utf8')), 'hex')
    order by t.issued_at desc, t.expires_at desc
    limit 1
    for update;

    if not found then
      outcome := 'invalid_code';
    elsif token.used_at is not null then
      outcome := 'already_used';
    -- 30 seconds allow for the time the request took to arrive.
    elsif seen < token.issued_at or seen > token.expires_at + interval '30 seconds' then
      outcome := 'expired';
    elsif token.member_id = caller then
      outcome := 'own_code';
    elsif not private.had_active_subscription(token.member_id, seen) then
      outcome := 'no_active_subscription';
    end if;
  end if;

  if outcome is not null then
    insert into public.offline_rejections (offline_id, gym_location_id, staff_id, seen_at, reason)
    values (p_offline_id, p_location, caller, seen, outcome);
    return outcome;
  end if;

  update public.access_tokens set used_at = now() where id = token.id;

  insert into public.check_ins
    (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id, offline_id)
  values (token.member_id, p_location, seen, p_method, caller, token.id, p_offline_id);

  return 'admitted';
end;
$$;

-- Newest first. Staff email helps an administrator follow up with the gym.
create function public.admin_list_offline_rejections()
returns table (
  id uuid, partner_name text, gym_name text, staff_email text,
  seen_at timestamptz, reason text, created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select r.id, p.legal_name, l.name, u.email::text, r.seen_at, r.reason, r.created_at
    from public.offline_rejections r
    join public.gym_locations l on l.id = r.gym_location_id
    join public.partners p on p.id = l.partner_id
    left join auth.users u on u.id = r.staff_id
    order by r.created_at desc, r.seen_at desc
    limit 500;
end;
$$;

revoke execute on function
  public.redeem_offline_code(uuid, text, uuid, text, timestamptz, timestamptz),
  public.admin_list_offline_rejections()
from public, anon;

grant execute on function
  public.redeem_offline_code(uuid, text, uuid, text, timestamptz, timestamptz),
  public.admin_list_offline_rejections()
to authenticated;
