-- Consent the database checks (CLAUDE.md, section 5).
--
-- Sign-up stored whatever consent version the phone sent, or none, and no
-- feature checked it. Now the database keeps the list of consent versions and
-- which one is current. Sign-up records consent only for the current one.
-- Without it, a member gets no check-in code and no workouts until they agree
-- in the app. Their rights (data copy, reports, profile, email, deletion,
-- membership and renewal) never depend on it. Publishing new wording
-- (supabase/seed/publish-consent-version.sql) asks every member again.

create table public.consent_versions (
  version text primary key check (char_length(version) between 1 and 50),
  published_at timestamptz not null default now(),
  is_current boolean not null default false
);
comment on table public.consent_versions is
  'Each consent wording, by version, and which one is current. The wording itself ships in the app.';
create unique index consent_versions_one_current on public.consent_versions (is_current) where is_current;
alter table public.consent_versions enable row level security;
revoke all on public.consent_versions from anon, authenticated;
create trigger consent_versions_audit
  after insert or update or delete on public.consent_versions
  for each row execute function private.write_audit_row();

-- Every member so far agreed to this wording.
insert into public.consent_versions (version, is_current) values ('draft-1', true);

create function private.current_consent_version()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select v.version from public.consent_versions v where v.is_current;
$$;
revoke execute on function private.current_consent_version() from public, anon, authenticated;

create function private.has_current_consent(target uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.members m
    where m.id = target and m.deleted_at is null
      and m.consent_version = private.current_consent_version());
$$;
revoke execute on function private.has_current_consent(uuid) from public, anon, authenticated;

-- What the app needs to decide whether to show the consent screen.
create function public.consent_status()
returns table (current_version text, my_version text, needs_consent boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select private.current_consent_version(),
         m.consent_version,
         m.consent_version is distinct from private.current_consent_version()
  from (select 1) as one
  left join public.members m on m.id = (select auth.uid()) and m.deleted_at is null;
$$;
revoke execute on function public.consent_status() from public, anon;
grant execute on function public.consent_status() to authenticated;

-- The member agrees in the app, to the current wording only.
create function public.give_consent(p_version text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  current_version text := private.current_consent_version();
begin
  if not exists (select 1 from public.members where id = caller and deleted_at is null) then
    raise exception 'no_account';
  end if;
  if p_version is null or p_version is distinct from current_version then
    raise exception 'wrong_version';
  end if;
  update public.members
    set consent_version = current_version, consented_at = now()
    where id = caller;
  -- That consent was given, never the wording.
  insert into public.audit_log (actor_id, action, entity, entity_id)
  values (caller, 'consent_given', 'members', caller);
end;
$$;
revoke execute on function public.give_consent(text) from public, anon;
grant execute on function public.give_consent(text) to authenticated;

CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  details jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  name_text text := nullif(left(btrim(details ->> 'full_name'), 100), '');
  emirate_text text := details ->> 'emirate_of_residence';
  version_text text := nullif(left(btrim(details ->> 'consent_version'), 50), '');
begin
  -- Only the current wording counts as consent. Anything else, or nothing,
  -- is stored as no consent; the member agrees in the app before using it.
  if version_text is distinct from private.current_consent_version() then
    version_text := null;
  end if;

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

CREATE OR REPLACE FUNCTION public.i_have_membership()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
  -- Membership features also need agreement to the current consent wording.
  select private.has_current_consent((select auth.uid())) and exists (
    select 1 from public.subscriptions
    where member_id = (select auth.uid())
      and status = 'active'
      and now() >= period_start
      and now() < period_end
  );
$$;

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
  if not private.has_current_consent(caller) then
    raise exception 'consent_required';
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
