-- When a member confirms a new sign-in email, their members row follows.
-- Uses synthetic test accounts only. Everything runs in a transaction and is rolled back.

begin;

select plan(7);

insert into auth.users (id, email) values
  ('71717171-7171-7171-7171-717171717171', 'old-address@example.test'),
  ('72727272-7272-7272-7272-727272727272', 'someone-else@example.test'),
  ('73737373-7373-7373-7373-737373737373', 'erased@example.test');

-- An erased account: the row keeps no details.
update public.members
  set email = null, full_name = null, deleted_at = now()
  where id = '73737373-7373-7373-7373-737373737373';

-- Supabase changes auth.users.email only once the link is clicked.
update auth.users set email = 'new-address@example.test'
  where id = '71717171-7171-7171-7171-717171717171';

select is(
  (select email from public.members where id = '71717171-7171-7171-7171-717171717171'),
  'new-address@example.test',
  'the members copy follows a confirmed change'
);

select is(
  (select email from public.members where id = '72727272-7272-7272-7272-727272727272'),
  'someone-else@example.test',
  'other members are untouched'
);

select is(
  (select count(*)::int from public.audit_log
    where action = 'member_email_changed'
      and entity_id = '71717171-7171-7171-7171-717171717171'),
  1,
  'the change is recorded in the audit log'
);

select ok(
  (select before is null and after is null from public.audit_log
    where action = 'member_email_changed'
      and entity_id = '71717171-7171-7171-7171-717171717171'),
  'the audit entry keeps neither address'
);

-- Saving the same address again records nothing new.
update auth.users set email = 'new-address@example.test'
  where id = '71717171-7171-7171-7171-717171717171';

select is(
  (select count(*)::int from public.audit_log
    where action = 'member_email_changed'
      and entity_id = '71717171-7171-7171-7171-717171717171'),
  1,
  'an unchanged address records nothing'
);

update auth.users set email = 'back-again@example.test'
  where id = '73737373-7373-7373-7373-737373737373';

select is(
  (select email from public.members where id = '73737373-7373-7373-7373-737373737373'),
  null,
  'an erased row stays erased'
);

-- Members still cannot write the copy themselves.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"71717171-7171-7171-7171-717171717171","role":"authenticated"}', true);

select throws_ok(
  $$update public.members set email = 'sneaky@example.test'$$,
  '42501',
  null,
  'a member cannot change the copy directly'
);

select * from finish();

rollback;
