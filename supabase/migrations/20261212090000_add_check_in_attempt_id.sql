-- The desk gives each check-in attempt an id, online ones too. If an online
-- check-in succeeds but the reply is lost, the desk saves the attempt and sends
-- it later with the same id. redeem_offline_code already answers 'admitted' for
-- an id that is on a visit, so the visit is counted once and not flagged.
-- The id is stored in check_ins.offline_id, which now holds any attempt id.
-- Apps that send no id keep working as before.

comment on column public.check_ins.offline_id is
  'Id of the desk''s check-in attempt, online or offline. A resend with this id is not counted again.';

drop function public.redeem_access_token(text, uuid, text);

create function public.redeem_access_token(
  p_code text,
  p_location uuid,
  p_method text,
  p_attempt_id uuid default null
)
returns table (result text, member_name text, admitted_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $$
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

revoke execute on function public.redeem_access_token(text, uuid, text, uuid) from public, anon;
grant execute on function public.redeem_access_token(text, uuid, text, uuid) to authenticated;
