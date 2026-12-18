-- Plan visit limits (CLAUDE.md section 5). Every admitted visit in the
-- current membership period counts. With none left, no code is issued, the
-- desk refuses, and an offline save is flagged and not counted. Plans
-- without a limit are unchanged. The limit is read from the plan.

-- The member's active period at a time: its plan's limit (null: unlimited)
-- and every visit admitted in that period.
create function private.visit_allowance(target uuid, at_time timestamptz)
returns table (visit_limit integer, visits_used integer)
language sql
stable
security definer
set search_path = ''
as $$
  select p.visit_limit,
         (select count(*)::int from public.check_ins c
           where c.member_id = target
             and c.checked_in_at >= s.period_start
             and c.checked_in_at < s.period_end)
  from public.subscriptions s
  left join public.plans p on p.id = s.plan_id
  where s.member_id = target
    and s.status = 'active'
    and at_time >= s.period_start
    and at_time < s.period_end
  order by s.period_end desc
  limit 1;
$$;
revoke execute on function private.visit_allowance(uuid, timestamptz) from public, anon, authenticated;

-- True when the period's visits are all used. Holds a lock on the member for
-- the rest of the transaction, so two desks cannot both admit the last visit.
create function private.visit_limit_reached(target uuid, at_time timestamptz)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform pg_advisory_xact_lock(hashtext('visits:' || target::text));
  return exists (
    select 1 from private.visit_allowance(target, at_time) a
    where a.visit_limit is not null and a.visits_used >= a.visit_limit);
end;
$$;
revoke execute on function private.visit_limit_reached(uuid, timestamptz) from public, anon, authenticated;

alter table public.offline_rejections drop constraint offline_rejections_reason_check;
alter table public.offline_rejections add constraint offline_rejections_reason_check
  check (reason in ('invalid_code', 'expired', 'already_used', 'too_old', 'no_active_subscription',
                    'own_code', 'location_unavailable', 'staff_removed', 'visit_limit_reached'));

CREATE OR REPLACE FUNCTION public.issue_access_token()
 RETURNS TABLE(code text, valid_until timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  -- 31 characters: no 0, O, 1, I or L.
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  caller uuid := auth.uid();
  new_code text := '';
  byte int;
begin
  if caller is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;
  if not private.has_active_subscription(caller) then
    raise exception 'no_active_subscription';
  end if;
  if private.visit_limit_reached(caller, now()) then
    raise exception 'visit_limit_reached';
  end if;

  perform pg_advisory_xact_lock(hashtext(caller::text));

  update public.access_tokens
    set expires_at = now()
    where member_id = caller and used_at is null and expires_at > now();

  while length(new_code) < 8 loop
    byte := get_byte(extensions.gen_random_bytes(1), 0);
    -- 248 = 31 * 8. Rejecting higher bytes keeps every character equally likely.
    if byte < 248 then
      new_code := new_code || substr(alphabet, (byte % 31) + 1, 1);
    end if;
  end loop;

  insert into public.access_tokens (member_id, token_hash, expires_at)
  values (
    caller,
    encode(sha256(convert_to(new_code, 'utf8')), 'hex'),
    now() + interval '60 seconds'
  );

  return query select new_code, now() + interval '60 seconds';
end;
$$;

CREATE OR REPLACE FUNCTION public.redeem_access_token(p_code text, p_location uuid, p_method text, p_attempt_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(result text, member_name text, admitted_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  caller uuid := auth.uid();
  token record;
  outcome text;
  clean_code text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
begin
  if caller is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;
  if p_method is null or p_method not in ('qr', 'short_code') then
    raise exception 'invalid_method' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.gym_staff s
    where s.user_id = caller and s.gym_location_id = p_location
  ) then
    return query select 'not_staff', null::text, null::timestamptz;
    return;
  end if;

  if not exists (
    select 1 from public.gym_locations l
    join public.partners p on p.id = l.partner_id
    where l.id = p_location and l.status = 'approved' and p.status = 'active'
  ) then
    return query select 'location_unavailable', null::text, null::timestamptz;
    return;
  end if;

  -- One redemption at a time per staff account, so the limit cannot be raced.
  perform pg_advisory_xact_lock(hashtext(caller::text));

  if p_attempt_id is not null then
    -- The same attempt again, for example after a lost reply: the first answer.
    return query
      select 'admitted', m.full_name, c.checked_in_at
      from public.check_ins c
      join public.members m on m.id = c.member_id
      where c.offline_id = p_attempt_id and c.verified_by = caller;
    if found then
      return;
    end if;
    if exists (select 1 from public.check_ins c where c.offline_id = p_attempt_id)
       or exists (select 1 from public.offline_rejections r where r.offline_id = p_attempt_id) then
      raise exception 'duplicate_id';
    end if;
  end if;

  if (
    select count(*) from public.redeem_attempts a
    where a.staff_id = caller and a.attempted_at > now() - interval '1 minute'
  ) >= 5 then
    return query select 'too_many_attempts', null::text, null::timestamptz;
    return;
  end if;

  -- Lock the token row, so two desks cannot use the same code.
  select t.id, t.member_id, t.used_at, t.expires_at into token
  from public.access_tokens t
  where t.token_hash = encode(sha256(convert_to(clean_code, 'utf8')), 'hex')
  order by t.issued_at desc, t.expires_at desc
  limit 1
  for update;

  if not found then
    outcome := 'invalid_code';
  elsif token.used_at is not null then
    outcome := 'already_used';
  elsif token.expires_at <= now() then
    outcome := 'expired';
  end if;

  if outcome is not null then
    insert into public.redeem_attempts (staff_id) values (caller);
    return query select outcome, null::text, null::timestamptz;
    return;
  end if;

  -- Visits drive partner payouts, so staff cannot admit themselves.
  if token.member_id = caller then
    return query select 'own_code', null::text, null::timestamptz;
    return;
  end if;

  -- Checked again at the door: a subscription may lapse after the code was issued.
  if not private.has_active_subscription(token.member_id) then
    return query select 'no_active_subscription', null::text, null::timestamptz;
    return;
  end if;

  -- A plan's visits for this period are all used. The code stays unused.
  if private.visit_limit_reached(token.member_id, now()) then
    return query select 'visit_limit_reached', null::text, null::timestamptz;
    return;
  end if;

  update public.access_tokens set used_at = now() where id = token.id;

  insert into public.check_ins
    (member_id, gym_location_id, verification_method, verified_by, token_id, offline_id)
  values (token.member_id, p_location, p_method, caller, token.id, p_attempt_id);

  -- The name lets staff check that the person at the desk is the member.
  return query
    select 'admitted', m.full_name, now()
    from public.members m where m.id = token.member_id;
end;
$$;

CREATE OR REPLACE FUNCTION public.redeem_offline_code(p_offline_id uuid, p_code text, p_location uuid, p_method text, p_seen_at timestamp with time zone, p_sent_at timestamp with time zone)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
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
    -- Someone removed from this branch: their unsent saves are recorded once,
    -- so administrators see them. Anyone else leaves no record.
    if not exists (
      select 1 from public.former_gym_staff f
      where f.user_id = caller and f.gym_location_id = p_location
    ) then
      return 'not_staff';
    end if;
    perform pg_advisory_xact_lock(hashtext(caller::text));
    -- A save admitted before removal, whose reply was lost, keeps its answer.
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
    insert into public.offline_rejections (offline_id, gym_location_id, staff_id, seen_at, reason)
    values (p_offline_id, p_location, caller, now() - (p_sent_at - p_seen_at), 'staff_removed');
    return 'staff_removed';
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
    elsif private.visit_limit_reached(token.member_id, seen) then
      outcome := 'visit_limit_reached';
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

-- As before, with the plan's visit limit and the visits used this period.
-- Its result changes, so it is created again with the same rights.
drop function public.my_membership();
create function public.my_membership()
returns table (
  is_member boolean,
  valid_until timestamptz,
  plan_name text,
  price numeric,
  currency text,
  billing_interval text,
  visit_limit integer,
  visits_used integer)
language sql
stable
security definer
set search_path = ''
as $$
  select
    s.id is not null,
    s.period_end,
    p.name,
    p.price,
    p.currency,
    p.billing_interval,
    p.visit_limit,
    case when s.id is null then null else a.visits_used end
  from (select 1) as one
  left join lateral (
    select id, plan_id, period_end
    from public.subscriptions
    where member_id = (select auth.uid())
      and status = 'active'
      and now() >= period_start
      and now() < period_end
    order by period_end desc
    limit 1
  ) s on true
  left join public.plans p on p.id = s.plan_id
  left join lateral private.visit_allowance((select auth.uid()), now()) a on true;
$$;
revoke execute on function public.my_membership() from public, anon;
grant execute on function public.my_membership() to authenticated;
