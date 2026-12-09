-- Check-in core: subscriptions, gym staff, access tokens, visits and an audit log.
-- Clients cannot write any of these tables. Tokens are issued and redeemed only
-- through the two functions at the end of this file.

-- ---------------------------------------------------------------- audit log
create table public.audit_log (
  id bigint generated always as identity primary key,
  actor_id uuid,
  action text not null,
  entity text not null,
  entity_id uuid,
  before jsonb,
  after jsonb,
  created_at timestamptz not null default now()
);
alter table public.audit_log enable row level security;
revoke all on public.audit_log from anon, authenticated;
-- Append-only: not even the service role may rewrite history through the API.
revoke update, delete, truncate on public.audit_log from service_role;

create function private.write_audit_row()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_row jsonb := case when tg_op = 'INSERT' then null else to_jsonb(old) end;
  new_row jsonb := case when tg_op = 'DELETE' then null else to_jsonb(new) end;
begin
  insert into public.audit_log (actor_id, action, entity, entity_id, before, after)
  values (
    auth.uid(), tg_op, tg_table_name,
    (coalesce(new_row, old_row) ->> 'id')::uuid,
    old_row, new_row
  );
  return null;
end;
$$;
revoke execute on function private.write_audit_row() from public, anon, authenticated;

create trigger partners_audit
  after insert or update or delete on public.partners
  for each row execute function private.write_audit_row();

-- ------------------------------------------------------------ subscriptions
-- Status and period only. Plans, prices and payments come later.
create table public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  -- restrict: subscription history is needed to reproduce partner settlements.
  member_id uuid not null references public.members (id) on delete restrict,
  status text not null default 'active' check (status in ('active', 'lapsed')),
  period_start timestamptz not null default now(),
  period_end timestamptz not null,
  created_at timestamptz not null default now(),
  check (period_end > period_start)
);
create index subscriptions_member_id_idx on public.subscriptions (member_id);
alter table public.subscriptions enable row level security;
revoke all on public.subscriptions from anon, authenticated;
grant select (id, status, period_start, period_end) on public.subscriptions to authenticated;
create policy subscriptions_select_own on public.subscriptions
  for select to authenticated
  using (member_id = (select auth.uid()));
create trigger subscriptions_audit
  after insert or update or delete on public.subscriptions
  for each row execute function private.write_audit_row();

-- ---------------------------------------------------------------- gym staff
-- Who may verify check-ins at which location. Assigned by administrators only.
create table public.gym_staff (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  gym_location_id uuid not null references public.gym_locations (id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (user_id, gym_location_id)
);
alter table public.gym_staff enable row level security;
revoke all on public.gym_staff from anon, authenticated;
grant select (user_id, gym_location_id) on public.gym_staff to authenticated;
create policy gym_staff_select_own on public.gym_staff
  for select to authenticated
  using (user_id = (select auth.uid()));
create trigger gym_staff_audit
  after insert or update or delete on public.gym_staff
  for each row execute function private.write_audit_row();

-- ------------------------------------------------- tokens, attempts, visits
-- Only the hash of a token is stored.
create table public.access_tokens (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.members (id) on delete cascade,
  token_hash text not null,
  issued_at timestamptz not null default now(),
  expires_at timestamptz not null,
  used_at timestamptz
);
create index access_tokens_token_hash_idx on public.access_tokens (token_hash);
create index access_tokens_member_id_idx on public.access_tokens (member_id);
alter table public.access_tokens enable row level security;
revoke all on public.access_tokens from anon, authenticated;

-- Failed redemptions per staff account, for the attempt limit.
create table public.redeem_attempts (
  id bigint generated always as identity primary key,
  staff_id uuid not null,
  attempted_at timestamptz not null default now()
);
create index redeem_attempts_staff_idx on public.redeem_attempts (staff_id, attempted_at);
alter table public.redeem_attempts enable row level security;
revoke all on public.redeem_attempts from anon, authenticated;

create table public.check_ins (
  id uuid primary key default gen_random_uuid(),
  -- restrict: visit history drives partner settlements and must not vanish.
  member_id uuid not null references public.members (id) on delete restrict,
  gym_location_id uuid not null references public.gym_locations (id) on delete restrict,
  checked_in_at timestamptz not null default now(),
  verification_method text not null check (verification_method in ('qr', 'short_code')),
  verified_by uuid not null,
  -- unique: the database itself refuses a second visit for one token.
  token_id uuid not null unique
);
create index check_ins_member_idx on public.check_ins (member_id, checked_in_at);
create index check_ins_location_idx on public.check_ins (gym_location_id, checked_in_at);
alter table public.check_ins enable row level security;
revoke all on public.check_ins from anon, authenticated;
grant select (id, gym_location_id, checked_in_at, verification_method)
  on public.check_ins to authenticated;
create policy check_ins_select_own on public.check_ins
  for select to authenticated
  using (member_id = (select auth.uid()));

-- ---------------------------------------------------------------- functions
create function private.has_active_subscription(target uuid)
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
      and now() >= period_start
      and now() < period_end
  );
$$;
revoke execute on function private.has_active_subscription(uuid) from public, anon, authenticated;

-- A new single-use code for the signed-in member, valid for 60 seconds.
-- Issuing a new code cancels any unused earlier one.
create function public.issue_access_token()
returns table (code text, valid_until timestamptz)
language plpgsql
security definer
set search_path = ''
as $$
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

-- Staff admit a member. Refusals are returned rather than raised, so that the
-- record of a failed attempt is kept.
create function public.redeem_access_token(p_code text, p_location uuid, p_method text)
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
    (member_id, gym_location_id, verification_method, verified_by, token_id)
  values (token.member_id, p_location, p_method, caller, token.id);

  -- The name lets staff check that the person at the desk is the member.
  return query
    select 'admitted', m.full_name, now()
    from public.members m where m.id = token.member_id;
end;
$$;

revoke execute on function public.issue_access_token() from public, anon;
revoke execute on function public.redeem_access_token(text, uuid, text) from public, anon;
grant execute on function public.issue_access_token() to authenticated;
grant execute on function public.redeem_access_token(text, uuid, text) to authenticated;
