-- Sign-up can send a name, an Emirate and a consent version with the new account.
-- The trigger saves them, and must never make sign-up fail because of bad values.
-- Uses synthetic test accounts only. Everything runs in a transaction and is rolled back.

begin;

select plan(11);

insert into auth.users (id, email, raw_user_meta_data) values
  ('a1111111-1111-1111-1111-111111111111', 'full@example.test',
   '{"full_name":"  Test Member  ","emirate_of_residence":"Dubai","consent_version":"draft-1","consented_at":"2000-01-01T00:00:00Z"}'),
  ('a2222222-2222-2222-2222-222222222222', 'bare@example.test', null),
  ('a3333333-3333-3333-3333-333333333333', 'odd@example.test',
   jsonb_build_object('full_name', repeat('x', 150), 'emirate_of_residence', 'Atlantis')),
  ('a4444444-4444-4444-4444-444444444444', 'blank@example.test',
   '{"full_name":"   ","consent_version":"  "}');

select is(
  (select full_name from public.members where id = 'a1111111-1111-1111-1111-111111111111'),
  'Test Member',
  'the name is saved, without surrounding spaces'
);

select is(
  (select emirate_of_residence from public.members where id = 'a1111111-1111-1111-1111-111111111111'),
  'Dubai',
  'the Emirate is saved'
);

select is(
  (select consent_version from public.members where id = 'a1111111-1111-1111-1111-111111111111'),
  'draft-1',
  'the consent wording version is saved'
);

select is(
  (select consented_at from public.members where id = 'a1111111-1111-1111-1111-111111111111'),
  now(),
  'the consent time comes from the server, not from the app'
);

select ok(
  (select consent_version is null and consented_at is null
     from public.members where id = 'a2222222-2222-2222-2222-222222222222'),
  'an account created without consent records none'
);

select is(
  (select emirate_of_residence from public.members where id = 'a3333333-3333-3333-3333-333333333333'),
  null,
  'an unknown Emirate is left blank'
);

select is(
  (select length(full_name) from public.members where id = 'a3333333-3333-3333-3333-333333333333'),
  100,
  'a very long name is cut to 100 characters'
);

select ok(
  (select full_name is null and consent_version is null and consented_at is null
     from public.members where id = 'a4444444-4444-4444-4444-444444444444'),
  'blank values are saved as empty, not as consent'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a1111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select is(
  (select consent_version from public.members),
  'draft-1',
  'a member can read their own consent version'
);

select throws_ok(
  $$update public.members set consent_version = 'other'$$,
  '42501',
  null,
  'a member cannot change the consent version'
);

select throws_ok(
  $$update public.members set consented_at = null$$,
  '42501',
  null,
  'a member cannot change the consent time'
);

select * from finish();

rollback;
