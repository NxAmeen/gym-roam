-- Two-step sign-in for the dashboard. Every admin and owner action already
-- passes one of the two checks below, so changing them covers all of them.
-- am_i_admin() and am_i_owner() still answer after the password alone, so the
-- page knows to ask for the code. Members are unaffected.

create or replace function private.require_admin()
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
  -- aal2: the code step was completed in this sign-in.
  if coalesce(auth.jwt() ->> 'aal', '') <> 'aal2' then
    raise exception 'second_step_required' using errcode = '42501';
  end if;
end;
$$;

create or replace function private.require_owner()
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
  if coalesce(auth.jwt() ->> 'aal', '') <> 'aal2' then
    raise exception 'second_step_required' using errcode = '42501';
  end if;
end;
$$;

-- For a lost phone. Run by hand only, through supabase/seed/reset-two-step.sql.
-- Returns how many authenticators were removed.
create function private.reset_two_step(p_email text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  account uuid;
  removed integer;
begin
  select u.id into account
    from auth.users u where lower(u.email) = lower(btrim(p_email));
  if account is null then
    raise exception 'account_not_found';
  end if;
  delete from auth.mfa_factors where user_id = account;
  get diagnostics removed = row_count;
  insert into public.audit_log (actor_id, action, entity, entity_id)
  values (auth.uid(), 'two_step_reset', 'users', account);
  return removed;
end;
$$;
revoke execute on function private.reset_two_step(text) from public, anon, authenticated;
