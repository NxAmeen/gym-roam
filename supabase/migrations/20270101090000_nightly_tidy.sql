-- Two changes to the nightly jobs.
--
-- 1. Check-in codes were kept forever. Each one says when a member opened the
--    app to enter a gym, and none is needed for long: a desk may send a saved
--    visit up to 24 hours later, and older ones are refused before the code is
--    looked up. Codes are now cleared two days after they end. The visit stays,
--    and its unique token_id still stops a second visit from the same code.
-- 2. Accounts due for deletion went in one step, so one account with a problem
--    would have stopped everyone's deletion. Each is now deleted on its own.

create function private.tidy_check_in_records()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.access_tokens where expires_at < now() - interval '2 days';
  -- The limits on wrong codes look back one minute.
  delete from public.redeem_attempts where attempted_at < now() - interval '1 day';
$$;
revoke execute on function private.tidy_check_in_records() from public, anon, authenticated;

-- 22:45 UTC is 02:45 in the UAE, after the account deletions.
select cron.schedule('tidy-check-in-records', '45 22 * * *', 'select private.tidy_check_in_records()');

create or replace function private.delete_due_accounts()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  due uuid;
  removed integer := 0;
begin
  for due in
    select m.id from public.members m
      where m.deleted_at is null
        and m.deletion_requested_at <= now() - interval '10 days'
      order by m.deletion_requested_at
  loop
    begin
      -- Checked again: the member may have cancelled a moment ago.
      delete from auth.users u
        using public.members m
        where u.id = due
          and m.id = u.id
          and m.deleted_at is null
          and m.deletion_requested_at <= now() - interval '10 days';
      if found then
        removed := removed + 1;
      end if;
    exception when others then
      -- Tried again tomorrow. Only the reason code is logged, not who.
      raise warning 'account deletion failed: %', sqlstate;
    end;
  end loop;
  return removed;
end;
$$;
