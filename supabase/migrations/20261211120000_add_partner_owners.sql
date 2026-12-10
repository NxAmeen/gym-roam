-- Gym owners. An administrator links an account to a business. The owner then
-- reads visit counts and times for that business's branches, and nothing else.
-- No function here returns who a member is.

create table public.partner_owners (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  partner_id uuid not null references public.partners (id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (user_id, partner_id)
);
alter table public.partner_owners enable row level security;
revoke all on public.partner_owners from anon, authenticated;
create trigger partner_owners_audit
  after insert or update or delete on public.partner_owners
  for each row execute function private.write_audit_row();

-- Branches the caller owns, through any business they are linked to.
create function private.owned_locations()
returns table (id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select l.id
  from public.gym_locations l
  join public.partner_owners o on o.partner_id = l.partner_id
  where o.user_id = (select auth.uid());
$$;
revoke execute on function private.owned_locations() from public, anon, authenticated;

create function private.require_owner()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.partner_owners where user_id = auth.uid()) then
    raise exception 'not_owner' using errcode = '42501';
  end if;
end;
$$;
revoke execute on function private.require_owner() from public, anon, authenticated;

-- --------------------------------------------------------------------- owners
create function public.am_i_owner()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.partner_owners where user_id = auth.uid());
$$;

create function public.owner_list_locations()
returns table (id uuid, partner_name text, name text, emirate text, address text, status text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_owner();
  return query
    select l.id, p.legal_name, l.name, l.emirate, l.address, l.status
    from public.gym_locations l
    join public.partners p on p.id = l.partner_id
    where l.id in (select o.id from private.owned_locations() o)
    order by p.legal_name, l.name;
end;
$$;

-- Days are UAE days. Only days with visits are returned.
create function public.owner_visit_counts(p_from date, p_to date)
returns table (gym_location_id uuid, day date, visits integer)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_owner();
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 91 then
    raise exception 'bad_range';
  end if;
  return query
    select c.gym_location_id,
           (c.checked_in_at at time zone 'Asia/Dubai')::date as visit_day,
           count(*)::integer
    from public.check_ins c
    where c.gym_location_id in (select o.id from private.owned_locations() o)
      and c.checked_in_at >= (p_from::timestamp at time zone 'Asia/Dubai')
      and c.checked_in_at < ((p_to + 1)::timestamp at time zone 'Asia/Dubai')
    group by c.gym_location_id, visit_day
    order by c.gym_location_id, visit_day;
end;
$$;

create function public.owner_visit_times(p_location uuid, p_day date)
returns table (checked_in_at timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_owner();
  -- The same answer whether the branch is someone else's or does not exist.
  if not exists (select 1 from private.owned_locations() o where o.id = p_location) then
    raise exception 'not_found';
  end if;
  return query
    select c.checked_in_at
    from public.check_ins c
    where c.gym_location_id = p_location
      and c.checked_in_at >= (p_day::timestamp at time zone 'Asia/Dubai')
      and c.checked_in_at < ((p_day + 1)::timestamp at time zone 'Asia/Dubai')
    order by c.checked_in_at;
end;
$$;

-- ------------------------------------------------------------- administrators
create function public.admin_list_owners()
returns table (partner_id uuid, user_id uuid, email text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select o.partner_id, o.user_id, u.email::text
    from public.partner_owners o
    join auth.users u on u.id = o.user_id
    order by u.email;
end;
$$;

-- The account must exist first, for example from the app's sign-up.
create function public.admin_add_owner(p_partner uuid, p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  account uuid;
begin
  perform private.require_admin();
  if not exists (select 1 from public.partners p where p.id = p_partner) then
    raise exception 'not_found';
  end if;
  select u.id into account
    from auth.users u where lower(u.email) = lower(btrim(p_email));
  if account is null then
    raise exception 'account_not_found';
  end if;
  insert into public.partner_owners (user_id, partner_id)
  values (account, p_partner)
  on conflict (user_id, partner_id) do nothing;
end;
$$;

create function public.admin_remove_owner(p_partner uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  delete from public.partner_owners o where o.partner_id = p_partner and o.user_id = p_user;
end;
$$;

revoke execute on function
  public.am_i_owner(),
  public.owner_list_locations(),
  public.owner_visit_counts(date, date),
  public.owner_visit_times(uuid, date),
  public.admin_list_owners(),
  public.admin_add_owner(uuid, text),
  public.admin_remove_owner(uuid, uuid)
from public, anon;

grant execute on function
  public.am_i_owner(),
  public.owner_list_locations(),
  public.owner_visit_counts(date, date),
  public.owner_visit_times(uuid, date),
  public.admin_list_owners(),
  public.admin_add_owner(uuid, text),
  public.admin_remove_owner(uuid, uuid)
to authenticated;
