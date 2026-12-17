-- Members change their sign-in email in the app. Supabase changes
-- auth.users.email only once the link sent to the new address is clicked.
-- members.email is a copy of it, so it follows here. Members still cannot
-- write the copy themselves (see 20261210090000_restrict_member_email_update.sql).

create function private.sync_member_email()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- An erased account keeps no details, so nothing is written back.
  update public.members
    set email = new.email
    where id = new.id and deleted_at is null;
  if found then
    -- Neither address is kept: the log must not hold personal data.
    insert into public.audit_log (actor_id, action, entity, entity_id)
    values (new.id, 'member_email_changed', 'members', new.id);
  end if;
  return new;
end;
$$;

revoke all on function private.sync_member_email() from public, anon, authenticated;

create trigger on_auth_user_email_changed
  after update of email on auth.users
  for each row
  when (old.email is distinct from new.email)
  execute function private.sync_member_email();
