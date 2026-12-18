-- A member's name is at most 100 characters, as at sign-up and in the app.
-- Members can change it directly, and the desk shows it at check-in, so the
-- database holds the limit. Made-up rows only. Everything is rolled back.

begin;

select plan(4);

insert into auth.users (id, email, raw_user_meta_data) values
  ('eb000000-0000-0000-0000-00000000000a', 'name-limit@example.test',
   jsonb_build_object('full_name', repeat('S', 150), 'consent_version', 'draft-1'));

-- 1. Sign-up still trims a long name to 100.
select is((select char_length(full_name) from public.members where id = 'eb000000-0000-0000-0000-00000000000a'),
  100, 'sign-up trims a long name to 100 characters');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"eb000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);

-- 2-3. A member can save 100 characters, not 101.
select lives_ok($$update public.members set full_name = repeat('a', 100) where id = auth.uid()$$,
  'a member can save a 100-character name');
select throws_ok($$update public.members set full_name = repeat('a', 101) where id = auth.uid()$$,
  '23514', null, 'a member cannot save a 101-character name');

-- 4. Clearing the name is still allowed.
select lives_ok($$update public.members set full_name = null where id = auth.uid()$$,
  'a member can clear their name');

select * from finish();

rollback;
