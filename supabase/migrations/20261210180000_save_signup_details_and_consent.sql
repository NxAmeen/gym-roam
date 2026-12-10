-- Save the details a new member types at sign-up, and record their consent.
-- Clients get no update grant on the consent columns, so members can only read them.

alter table public.members
  add column consent_version text,
  add column consented_at timestamptz;

comment on column public.members.consent_version is 'Which consent wording the member agreed to at sign-up.';
comment on column public.members.consented_at is 'When it was recorded. Set by the database, never by the app.';

-- The sign-up details are typed by the user, so treat them as untrusted.
-- Bad values are trimmed or left empty, so they never make sign-up fail.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  details jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  name_text text := nullif(left(btrim(details ->> 'full_name'), 100), '');
  emirate_text text := details ->> 'emirate_of_residence';
  version_text text := nullif(left(btrim(details ->> 'consent_version'), 50), '');
begin
  if emirate_text not in (
    'Abu Dhabi', 'Dubai', 'Sharjah', 'Ajman',
    'Umm Al Quwain', 'Ras Al Khaimah', 'Fujairah'
  ) then
    emirate_text := null;
  end if;

  insert into public.members (id, email, full_name, emirate_of_residence, consent_version, consented_at)
  values (
    new.id,
    new.email,
    name_text,
    emirate_text,
    version_text,
    case when version_text is not null then now() end
  )
  on conflict (id) do nothing;
  return new;
end;
$$;
