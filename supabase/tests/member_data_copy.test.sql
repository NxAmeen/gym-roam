-- A member's copy of their own data: profile, membership periods, visits and
-- workouts. Never another member's, and no internal records. Uses made-up rows.
-- Everything is rolled back.

begin;

select plan(14);

-- A and B: members.
insert into auth.users (id, email) values
  ('c0000000-0000-0000-0000-00000000000a', 'md-a@example.test'),
  ('c0000000-0000-0000-0000-00000000000b', 'md-b@example.test');
update public.members
  set full_name = 'Member A', emirate_of_residence = 'Dubai', consent_version = 'test-1',
      consented_at = '2026-01-01 00:00+04'
  where id = 'c0000000-0000-0000-0000-00000000000a';
update public.members set full_name = 'Member B'
  where id = 'c0000000-0000-0000-0000-00000000000b';

insert into public.plans (id, name, price) values
  ('c2000000-0000-0000-0000-000000000001', 'Data Test Plan', 300);
insert into public.partners (id, legal_name, status) values
  ('c3000000-0000-0000-0000-000000000001', 'Data Test Partner', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('c4000000-0000-0000-0000-000000000001', 'c3000000-0000-0000-0000-000000000001', 'Data Test Branch', 'Dubai', '1 Test Street', 'approved');

insert into public.subscriptions (member_id, plan_id, status, period_start, period_end) values
  ('c0000000-0000-0000-0000-00000000000a', 'c2000000-0000-0000-0000-000000000001', 'active',
   '2026-01-01 00:00+04', '2026-02-01 00:00+04'),
  ('c0000000-0000-0000-0000-00000000000b', 'c2000000-0000-0000-0000-000000000001', 'active',
   '2026-01-01 00:00+04', '2026-02-01 00:00+04');

insert into public.check_ins (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id) values
  ('c0000000-0000-0000-0000-00000000000a', 'c4000000-0000-0000-0000-000000000001',
   '2026-01-05 10:00+04', 'qr', 'c0000000-0000-0000-0000-0000000000ff', gen_random_uuid()),
  ('c0000000-0000-0000-0000-00000000000b', 'c4000000-0000-0000-0000-000000000001',
   '2026-01-06 10:00+04', 'short_code', 'c0000000-0000-0000-0000-0000000000ff', gen_random_uuid());

insert into public.workouts (id, title, level, duration_min, category, status, source) values
  ('c5000000-0000-0000-0000-000000000001', 'Data Test Workout', 'beginner', 20, 'strength', 'approved', 'own');
insert into public.workout_logs (member_id, workout_id, completed_at, duration_min) values
  ('c0000000-0000-0000-0000-00000000000a', 'c5000000-0000-0000-0000-000000000001', '2026-01-07 10:00+04', 25),
  ('c0000000-0000-0000-0000-00000000000b', 'c5000000-0000-0000-0000-000000000001', '2026-01-08 10:00+04', 30);

-- 1. Signed-out users cannot call it.
select ok(not has_function_privilege('anon', 'public.my_data()', 'execute'),
  'anon cannot get a data copy');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select set_config('test.copy', public.my_data()::text, true);

-- 2-3. The four parts, and the profile with its consent record.
select results_eq(
  $$select k from jsonb_object_keys(current_setting('test.copy')::jsonb) k order by k$$,
  $$values ('billing'::text), ('generated_at'), ('memberships'), ('profile'), ('programs'), ('visits'), ('workouts')$$,
  'the copy has the profile, memberships, billing, programs, visits and workouts');
select is(
  current_setting('test.copy')::jsonb -> 'profile' ->> 'full_name'
    || ' | ' || (current_setting('test.copy')::jsonb -> 'profile' ->> 'email')
    || ' | ' || (current_setting('test.copy')::jsonb -> 'profile' ->> 'emirate_of_residence')
    || ' | ' || (current_setting('test.copy')::jsonb -> 'profile' ->> 'consent_version'),
  'Member A | md-a@example.test | Dubai | test-1',
  'the profile and consent record are included');

-- 4-6. Only their own rows, with readable names.
select is(
  jsonb_path_query_array(current_setting('test.copy')::jsonb, '$.memberships[*].plan'),
  '["Data Test Plan"]'::jsonb, 'only their own membership period, with the plan name');
select is(
  jsonb_path_query_array(current_setting('test.copy')::jsonb, '$.visits[*].gym'),
  '["Data Test Branch"]'::jsonb, 'only their own visit, with the gym name');
select is(
  jsonb_path_query_array(current_setting('test.copy')::jsonb, '$.workouts[*].duration_min'),
  '[25]'::jsonb, 'only their own workout history');

-- 7. The price they paid is included.
select is((current_setting('test.copy')::jsonb -> 'memberships' -> 0 ->> 'price_aed')::numeric,
  300::numeric, 'the price of the period is included');

-- 8. Nothing of member B, and no internal records.
select ok(
  current_setting('test.copy') !~* '(Member B|md-b@|token|hash|verified_by|settlement|partner_id|member_id)',
  'no other member and no internal records are in the copy');

-- 9. Each copy is logged, with no data in the log.
reset role;
select results_eq(
  $$select count(*)::int, count(before)::int + count(after)::int from public.audit_log
      where action = 'data_copy' and entity_id = 'c0000000-0000-0000-0000-00000000000a'$$,
  $$values (1, 0)$$, 'giving a copy is logged without the data');

-- 10. Members' own access to the tables is unchanged.
select ok(not has_column_privilege('authenticated', 'public.subscriptions', 'amount_aed', 'select'),
  'members still cannot read the price column directly');

-- 11-12. Still available during the 10-day deletion wait.
set local role authenticated;
select public.request_account_deletion();
select lives_ok($$select public.my_data()$$, 'a copy is still given after asking for deletion');
select ok((public.my_data() -> 'profile' ->> 'deletion_requested_at') is not null,
  'the copy shows that deletion was asked for');

-- 13. A signed-in account without a member profile gets nothing.
select set_config('request.jwt.claims', '{"sub":"c0000000-0000-0000-0000-0000000000ee","role":"authenticated"}', true);
select throws_ok($$select public.my_data()$$, 'P0001', 'no_account',
  'an account with no member profile is refused');

-- 14. After erasing, an old sign-in cannot fetch the records that remain.
reset role;
delete from auth.users where id = 'c0000000-0000-0000-0000-00000000000a';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select throws_ok($$select public.my_data()$$, 'P0001', 'no_account',
  'an erased account is refused');

select * from finish();

rollback;
