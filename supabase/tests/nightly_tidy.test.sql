-- The nightly jobs: old check-in codes are cleared, and one account that cannot
-- be deleted does not hold up the others (ADR-005, ADR-010). Uses made-up rows
-- only. Everything is rolled back.

begin;

select plan(13);

insert into auth.users (id, email) values
  ('fd000000-0000-0000-0000-000000000001', 'tidy-1@example.test'),
  ('fd000000-0000-0000-0000-000000000002', 'tidy-2@example.test'),
  ('fd000000-0000-0000-0000-000000000003', 'tidy-3@example.test');
insert into public.partners (id, legal_name, status) values
  ('fd100000-0000-0000-0000-000000000001', 'Tidy Gym', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('fd200000-0000-0000-0000-000000000001', 'fd100000-0000-0000-0000-000000000001', 'Tidy Branch', 'Dubai', 'x', 'approved');

-- One code still valid, one a desk may still send after a day offline, one old
-- and never used, and one old and used for a visit.
insert into public.access_tokens (id, member_id, token_hash, expires_at, used_at) values
  ('fd300000-0000-0000-0000-000000000001', 'fd000000-0000-0000-0000-000000000001', 'tidy-valid', now() + interval '1 minute', null),
  ('fd300000-0000-0000-0000-000000000002', 'fd000000-0000-0000-0000-000000000001', 'tidy-offline', now() - interval '25 hours', null),
  ('fd300000-0000-0000-0000-000000000003', 'fd000000-0000-0000-0000-000000000001', 'tidy-old', now() - interval '3 days', null),
  ('fd300000-0000-0000-0000-000000000004', 'fd000000-0000-0000-0000-000000000001', 'tidy-used', now() - interval '3 days', now() - interval '3 days');
insert into public.check_ins (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id) values
  ('fd000000-0000-0000-0000-000000000001', 'fd200000-0000-0000-0000-000000000001', now() - interval '3 days', 'qr',
   'fd000000-0000-0000-0000-000000000002', 'fd300000-0000-0000-0000-000000000004');
insert into public.redeem_attempts (staff_id, attempted_at) values
  ('fd000000-0000-0000-0000-000000000002', now()),
  ('fd000000-0000-0000-0000-000000000002', now() - interval '2 days');

-- 1-2. Nobody signed in can run the jobs.
select ok(not has_function_privilege('authenticated', 'private.tidy_check_in_records()', 'execute'),
  'a signed-in person cannot run the clean-up');
select ok(not has_function_privilege('authenticated', 'private.delete_due_accounts()', 'execute'),
  'a signed-in person cannot run the deletions');

-- 3-7. What goes and what stays.
select lives_ok('select private.tidy_check_in_records()', 'the clean-up runs');
select is((select count(*)::int from public.access_tokens where token_hash in ('tidy-old', 'tidy-used')), 0,
  'codes that ended over two days ago are cleared');
select is((select count(*)::int from public.access_tokens where token_hash in ('tidy-valid', 'tidy-offline')), 2,
  'a valid code, and one a desk may still send, stay');
select is((select count(*)::int from public.check_ins where token_id = 'fd300000-0000-0000-0000-000000000004'), 1,
  'the visit itself stays');
select is((select count(*)::int from public.redeem_attempts where staff_id = 'fd000000-0000-0000-0000-000000000002'), 1,
  'only old wrong-code attempts are cleared');

-- 8. A cleared code can still never be used for a second visit.
select throws_ok(
  $$insert into public.check_ins (member_id, gym_location_id, verification_method, verified_by, token_id)
    values ('fd000000-0000-0000-0000-000000000001', 'fd200000-0000-0000-0000-000000000001', 'qr',
            'fd000000-0000-0000-0000-000000000002', 'fd300000-0000-0000-0000-000000000004')$$,
  '23505', null, 'one code still makes one visit');

-- 9-12. Something blocks the middle account. The other two still go.
create function pg_temp.block_one() returns trigger language plpgsql as $$
begin
  if old.id = 'fd000000-0000-0000-0000-000000000002' then
    raise exception 'made-up problem';
  end if;
  return old;
end;
$$;
create trigger tidy_block_one before delete on auth.users
  for each row execute function pg_temp.block_one();
update public.members set deletion_requested_at = now() - interval '11 days' + interval '1 minute' * right(id::text, 1)::int
  where id::text like 'fd000000-%';

select is(private.delete_due_accounts(), 2, 'the accounts without a problem are deleted');
select is((select array_agg(id::text) from auth.users where id::text like 'fd000000-%'),
  array['fd000000-0000-0000-0000-000000000002'], 'only the blocked account is left');
drop trigger tidy_block_one on auth.users;
select is(private.delete_due_accounts(), 1, 'it goes on the next night, once the problem is fixed');
select is((select count(*)::int from public.members where id::text like 'fd000000-%' and email is not null), 0,
  'no personal details are left');

-- 13. Both jobs are planned.
select is((select count(*)::int from cron.job where jobname in ('delete-due-accounts', 'tidy-check-in-records')), 2,
  'both nightly jobs are planned');

select * from finish();
rollback;
