-- The member phone column was never used, so it is gone: nothing holds it, a
-- member cannot write it, the data copy no longer carries it, and erasing an
-- account still works. Uses made-up rows only. Everything is rolled back.

begin;

select plan(6);

insert into auth.users (id, email, raw_user_meta_data) values
  ('ea000000-0000-0000-0000-00000000000a', 'nophone-a@example.test', '{"full_name":"Member A"}');

-- 1. The column is gone.
select hasnt_column('public', 'members', 'phone', 'members hold no phone number');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"ea000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);

-- 2. A member cannot write one.
select throws_ok($$update public.members set phone = '000' where id = auth.uid()$$,
  '42703', null, 'a member cannot save a phone number');

-- 3-4. The data copy has no phone, and still has the rest of the profile.
select set_config('test.copy', public.my_data()::text, true);
select ok(not (current_setting('test.copy')::jsonb -> 'profile' ? 'phone'),
  'the data copy has no phone');
select is(current_setting('test.copy')::jsonb -> 'profile' ->> 'full_name', 'Member A',
  'the rest of the profile is still there');

-- 5-6. Erasing the account still clears the personal details.
reset role;
delete from auth.users where id = 'ea000000-0000-0000-0000-00000000000a';
select ok(
  (select full_name is null and email is null and emirate_of_residence is null and deleted_at is not null
     from public.members where id = 'ea000000-0000-0000-0000-00000000000a'),
  'erasing still clears name, email and Emirate');
select is((select count(*)::int from public.audit_log
            where action = 'account_deleted' and entity_id = 'ea000000-0000-0000-0000-00000000000a'),
  1, 'the erase is still logged');

select * from finish();

rollback;
