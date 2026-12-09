-- Create the members table, with row-level security (RLS).
-- Each row links to a Supabase Auth user. Members can read and update only their own row.
-- Inserts happen through a server function later, not from the client.

create table public.members (
  id uuid primary key references auth.users (id) on delete cascade,
  full_name text,
  phone text,
  email text,
  emirate_of_residence text check (
    emirate_of_residence in (
      'Abu Dhabi',
      'Dubai',
      'Sharjah',
      'Ajman',
      'Umm Al Quwain',
      'Ras Al Khaimah',
      'Fujairah'
    )
  ),
  created_at timestamptz not null default now()
);

comment on table public.members is 'Member profiles. One row per Supabase Auth user. Row-level security applies.';

alter table public.members enable row level security;

-- Remove default grants from client roles, then grant only what the policies allow.
revoke all on public.members from anon, authenticated;
grant select on public.members to authenticated;
grant update (full_name, phone, email, emirate_of_residence) on public.members to authenticated;

create policy members_select_own
  on public.members
  for select
  to authenticated
  using (id = (select auth.uid()));

create policy members_update_own
  on public.members
  for update
  to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));
