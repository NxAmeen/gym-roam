-- Account deletion. A member asks for it and has 10 days to change their mind.
-- Then the login is removed and their personal details are erased. Visit and
-- subscription records stay, because partner payouts are calculated from them.

create extension if not exists pg_cron;

alter table public.members
  add column deletion_requested_at timestamptz,
  add column deleted_at timestamptz;

comment on column public.members.deletion_requested_at is 'When the member asked for deletion. Null if not asked or cancelled.';
comment on column public.members.deleted_at is 'When the personal details were erased.';

-- The member row must outlive the login, so it no longer disappears with it.
-- The trigger further down erases the details instead.
alter table public.members drop constraint members_id_fkey;

-- A sign-in token stays valid for a while after deletion. It must not be able
-- to write details back into the erased row.
drop policy members_update_own on public.members;
create policy members_update_own
  on public.members
  for update
  to authenticated
  using (id = (select auth.uid()) and deleted_at is null)
  with check (id = (select auth.uid()) and deleted_at is null);

-- ------------------------------------------------------------ ask and cancel
-- Returns the date the account will be deleted, or null if there is no account.
create function public.request_account_deletion()
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  requested timestamptz;
begin
  if caller is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;

  -- Asking again keeps the first date.
  update public.members
    set deletion_requested_at = now()
    where id = caller and deleted_at is null and deletion_requested_at is null;
  if found then
    insert into public.audit_log (actor_id, action, entity, entity_id)
    values (caller, 'deletion_requested', 'members', caller);
  end if;

  select deletion_requested_at into requested
    from public.members where id = caller and deleted_at is null;
  return requested + interval '10 days';
end;
$$;

create function public.cancel_account_deletion()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
begin
  if caller is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;

  update public.members
    set deletion_requested_at = null
    where id = caller and deleted_at is null and deletion_requested_at is not null;
  if found then
    insert into public.audit_log (actor_id, action, entity, entity_id)
    values (caller, 'deletion_cancelled', 'members', caller);
  end if;
end;
$$;

revoke execute on function public.request_account_deletion() from public, anon;
revoke execute on function public.cancel_account_deletion() from public, anon;
grant execute on function public.request_account_deletion() to authenticated;
grant execute on function public.cancel_account_deletion() to authenticated;

-- ------------------------------------------------------------------- erasing
-- Runs however the login is removed: by the daily job or by an administrator.
create function private.erase_member()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.members
    set full_name = null,
        phone = null,
        email = null,
        emirate_of_residence = null,
        deleted_at = now()
    where id = old.id and deleted_at is null;
  if found then
    insert into public.audit_log (actor_id, action, entity, entity_id)
    values (auth.uid(), 'account_deleted', 'members', old.id);
  end if;

  update public.subscriptions
    set status = 'lapsed'
    where member_id = old.id and status = 'active';
  delete from public.access_tokens where member_id = old.id;

  -- The login system's own log: keep the entries, remove who it was.
  update auth.audit_log_entries
    set payload = (payload::jsonb - 'actor_username' - 'actor_name' - 'traits')::json,
        ip_address = case when payload ->> 'actor_id' = old.id::text then '' else ip_address end
    where payload ->> 'actor_id' = old.id::text
       or payload -> 'traits' ->> 'user_id' = old.id::text;

  return null;
end;
$$;
revoke execute on function private.erase_member() from public, anon, authenticated;

create trigger on_auth_user_deleted
  after delete on auth.users
  for each row
  execute function private.erase_member();

-- ------------------------------------------------------------------ daily job
create function private.delete_due_accounts()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  removed integer;
begin
  delete from auth.users u
    using public.members m
    where m.id = u.id
      and m.deleted_at is null
      and m.deletion_requested_at <= now() - interval '10 days';
  get diagnostics removed = row_count;
  return removed;
end;
$$;
revoke execute on function private.delete_due_accounts() from public, anon, authenticated;

-- 22:15 UTC is 02:15 in the UAE.
select cron.schedule('delete-due-accounts', '15 22 * * *', 'select private.delete_due_accounts()');
