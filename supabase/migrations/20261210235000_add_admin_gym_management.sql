-- Administrators add and approve gyms. Every action checks inside the database
-- that the caller is an administrator, so the web page is never trusted.
-- Nothing a client can call adds an administrator.

create table public.admins (
  id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.admins enable row level security;
revoke all on public.admins from anon, authenticated;
create trigger admins_audit
  after insert or update or delete on public.admins
  for each row execute function private.write_audit_row();

-- Licence and contact details are personal data. They are kept apart from
-- partners, so that audit rows never contain them.
create table public.partner_private (
  partner_id uuid primary key references public.partners (id) on delete cascade,
  trade_licence_number text not null,
  contact_name text not null,
  contact_email text,
  contact_phone text,
  updated_at timestamptz not null default now(),
  check (contact_email is not null or contact_phone is not null)
);
alter table public.partner_private enable row level security;
revoke all on public.partner_private from anon, authenticated;

create trigger gym_locations_audit
  after insert or update or delete on public.gym_locations
  for each row execute function private.write_audit_row();

create function private.require_admin()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.admins where id = auth.uid()) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
end;
$$;
revoke execute on function private.require_admin() from public, anon, authenticated;

create function public.am_i_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.admins where id = auth.uid());
$$;

create function public.admin_list_partners()
returns table (
  id uuid,
  legal_name text,
  status text,
  trade_licence_number text,
  contact_name text,
  contact_email text,
  contact_phone text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select p.id, p.legal_name, p.status,
           d.trade_licence_number, d.contact_name, d.contact_email, d.contact_phone
    from public.partners p
    left join public.partner_private d on d.partner_id = p.id
    order by p.legal_name;
end;
$$;

create function public.admin_list_locations()
returns table (id uuid, partner_id uuid, name text, emirate text, address text, status text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select l.id, l.partner_id, l.name, l.emirate, l.address, l.status
    from public.gym_locations l
    order by l.name;
end;
$$;

create function public.admin_add_partner(p_legal_name text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  clean_name text := nullif(left(btrim(p_legal_name), 200), '');
  new_id uuid;
begin
  perform private.require_admin();
  if clean_name is null then
    raise exception 'name_required';
  end if;
  insert into public.partners (legal_name) values (clean_name) returning partners.id into new_id;
  return new_id;
end;
$$;

create function public.admin_save_partner_details(
  p_partner uuid, p_licence text, p_contact_name text, p_email text, p_phone text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  licence text := nullif(left(btrim(p_licence), 100), '');
  person text := nullif(left(btrim(p_contact_name), 100), '');
  email text := nullif(left(btrim(p_email), 200), '');
  phone text := nullif(left(btrim(p_phone), 30), '');
begin
  perform private.require_admin();
  if not exists (select 1 from public.partners p where p.id = p_partner) then
    raise exception 'not_found';
  end if;
  if licence is null or person is null or (email is null and phone is null) then
    raise exception 'details_required';
  end if;

  insert into public.partner_private
    (partner_id, trade_licence_number, contact_name, contact_email, contact_phone)
  values (p_partner, licence, person, email, phone)
  on conflict (partner_id) do update
    set trade_licence_number = excluded.trade_licence_number,
        contact_name = excluded.contact_name,
        contact_email = excluded.contact_email,
        contact_phone = excluded.contact_phone,
        updated_at = now();

  -- Records that they changed, not what they are.
  insert into public.audit_log (actor_id, action, entity, entity_id)
  values (auth.uid(), 'partner_details_changed', 'partners', p_partner);
end;
$$;

create function public.admin_set_partner_status(p_partner uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  if p_status = 'active'
     and not exists (select 1 from public.partner_private d where d.partner_id = p_partner) then
    raise exception 'details_required';
  end if;
  update public.partners p set status = p_status where p.id = p_partner;
  if not found then
    raise exception 'not_found';
  end if;
end;
$$;

create function public.admin_add_location(
  p_partner uuid, p_name text, p_emirate text, p_address text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  clean_name text := nullif(left(btrim(p_name), 200), '');
  clean_address text := nullif(left(btrim(p_address), 300), '');
  new_id uuid;
begin
  perform private.require_admin();
  if clean_name is null or clean_address is null then
    raise exception 'name_required';
  end if;
  insert into public.gym_locations (partner_id, name, emirate, address)
  values (p_partner, clean_name, p_emirate, clean_address)
  returning gym_locations.id into new_id;
  return new_id;
end;
$$;

create function public.admin_set_location_status(p_location uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  update public.gym_locations l set status = p_status where l.id = p_location;
  if not found then
    raise exception 'not_found';
  end if;
end;
$$;

revoke execute on function
  public.am_i_admin(),
  public.admin_list_partners(),
  public.admin_list_locations(),
  public.admin_add_partner(text),
  public.admin_save_partner_details(uuid, text, text, text, text),
  public.admin_set_partner_status(uuid, text),
  public.admin_add_location(uuid, text, text, text),
  public.admin_set_location_status(uuid, text)
from public, anon;

grant execute on function
  public.am_i_admin(),
  public.admin_list_partners(),
  public.admin_list_locations(),
  public.admin_add_partner(text),
  public.admin_save_partner_details(uuid, text, text, text, text),
  public.admin_set_partner_status(uuid, text),
  public.admin_add_location(uuid, text, text, text),
  public.admin_set_location_status(uuid, text)
to authenticated;
