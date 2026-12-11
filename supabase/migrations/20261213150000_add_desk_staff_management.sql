-- Front-desk staff, managed by administrators on the dashboard. The account must
-- exist first, for example from the app's sign-up. Removal takes effect at once.
-- Offline saves sent by someone removed from a branch are refused and shown to
-- administrators, instead of staying on the desk phone.

-- Who was removed from which branch. Administrators only.
create table public.former_gym_staff (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  gym_location_id uuid not null references public.gym_locations (id) on delete cascade,
  removed_by uuid,
  removed_at timestamptz not null default now(),
  unique (user_id, gym_location_id)
);
alter table public.former_gym_staff enable row level security;
revoke all on public.former_gym_staff from anon, authenticated;
create trigger former_gym_staff_audit
  after insert or update or delete on public.former_gym_staff
  for each row execute function private.write_audit_row();

alter table public.offline_rejections drop constraint offline_rejections_reason_check;
alter table public.offline_rejections add constraint offline_rejections_reason_check
  check (reason in (
    'invalid_code', 'expired', 'already_used', 'too_old',
    'no_active_subscription', 'own_code', 'location_unavailable', 'staff_removed'));

-- --------------------------------------------------------------- dashboard
create function public.admin_list_staff()
returns table (gym_location_id uuid, user_id uuid, email text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select s.gym_location_id, s.user_id, u.email::text
    from public.gym_staff s
    join auth.users u on u.id = s.user_id
    order by u.email;
end;
$$;

create function public.admin_add_staff(p_location uuid, p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  account uuid;
begin
  perform private.require_admin();
  if not exists (select 1 from public.gym_locations l where l.id = p_location) then
    raise exception 'not_found';
  end if;
  select u.id into account
    from auth.users u where lower(u.email) = lower(btrim(p_email));
  if account is null then
    raise exception 'account_not_found';
  end if;
  insert into public.gym_staff (user_id, gym_location_id)
  values (account, p_location)
  on conflict (user_id, gym_location_id) do nothing;
end;
$$;

create function public.admin_remove_staff(p_location uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  delete from public.gym_staff s where s.gym_location_id = p_location and s.user_id = p_user;
  if found then
    insert into public.former_gym_staff (user_id, gym_location_id, removed_by)
    values (p_user, p_location, auth.uid())
    on conflict (user_id, gym_location_id)
      do update set removed_by = excluded.removed_by, removed_at = now();
  end if;
end;
$$;

revoke execute on function
  public.admin_list_staff(),
  public.admin_add_staff(uuid, text),
  public.admin_remove_staff(uuid, uuid)
from public, anon;

grant execute on function
  public.admin_list_staff(),
  public.admin_add_staff(uuid, text),
  public.admin_remove_staff(uuid, uuid)
to authenticated;

-- ------------------------------------------------------- offline check-in
-- Unchanged except where the caller is not staff at the branch.
create or replace function public.redeem_offline_code(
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
