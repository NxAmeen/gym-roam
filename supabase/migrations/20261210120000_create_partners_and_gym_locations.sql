-- Partner gym businesses and their branches.
-- Members may only read approved locations of active partners. No client can write.
-- Licence and contact details are left out until onboarding is built.

create table public.partners (
  id uuid primary key default gen_random_uuid(),
  legal_name text not null,
  status text not null default 'pending' check (status in ('pending', 'active', 'suspended')),
  created_at timestamptz not null default now()
);

create table public.gym_locations (
  id uuid primary key default gen_random_uuid(),
  -- restrict: a partner with locations cannot be deleted, so history is kept.
  partner_id uuid not null references public.partners (id) on delete restrict,
  name text not null,
  emirate text not null check (
    emirate in (
      'Abu Dhabi',
      'Dubai',
      'Sharjah',
      'Ajman',
      'Umm Al Quwain',
      'Ras Al Khaimah',
      'Fujairah'
    )
  ),
  address text not null,
  latitude double precision,
  longitude double precision,
  status text not null default 'pending' check (status in ('pending', 'approved', 'suspended')),
  created_at timestamptz not null default now()
);

create index gym_locations_partner_id_idx on public.gym_locations (partner_id);
create index gym_locations_emirate_idx on public.gym_locations (emirate);

alter table public.partners enable row level security;
alter table public.gym_locations enable row level security;

-- partners has no policy and no client grant, so clients cannot reach it.
revoke all on public.partners from anon, authenticated;
revoke all on public.gym_locations from anon, authenticated;
grant select (id, name, emirate, address, latitude, longitude)
  on public.gym_locations to authenticated;

-- The policy needs the partner's status, which members cannot read themselves.
-- The helper lives in a schema the API does not expose.
create schema if not exists private;
grant usage on schema private to authenticated;

create function private.is_partner_active(target uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.partners where id = target and status = 'active'
  );
$$;

revoke execute on function private.is_partner_active(uuid) from public, anon;
grant execute on function private.is_partner_active(uuid) to authenticated;

create policy gym_locations_select_listed
  on public.gym_locations
  for select
  to authenticated
  using (status = 'approved' and private.is_partner_active(partner_id));
