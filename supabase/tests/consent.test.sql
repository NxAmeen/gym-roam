-- Consent the database checks. Sign-up records consent only for the current
-- version. Without current consent a member gets no check-in code and no
-- workouts, until they agree in the app. Their rights (data copy, reports,
-- deletion) never depend on it. Publishing new wording asks everyone again.
-- Made-up rows only. Everything is rolled back.

begin;

select plan(27);

-- A: agreed to the current version at sign-up. B: sent an invented version.
-- C: sent none. E: agreed, then erased.
insert into auth.users (id, email, raw_user_meta_data) values
  ('ec000000-0000-0000-0000-00000000000a', 'consent-a@example.test', '{"consent_version":"draft-1"}'),
  ('ec000000-0000-0000-0000-00000000000b', 'consent-b@example.test', '{"consent_version":"v999-never-shown"}'),
  ('ec000000-0000-0000-0000-00000000000c', 'consent-c@example.test', '{}'),
  ('ec000000-0000-0000-0000-00000000000e', 'consent-e@example.test', '{"consent_version":"draft-1"}');
insert into public.plans (id, name, price) values ('ec200000-0000-0000-0000-000000000001', 'Consent Plan', 300);
insert into public.subscriptions (member_id, plan_id, status, period_start, period_end)
select m, 'ec200000-0000-0000-0000-000000000001', 'active', now() - interval '1 day', now() + interval '20 days'
from unnest(array['ec000000-0000-0000-0000-00000000000a', 'ec000000-0000-0000-0000-00000000000b',
                  'ec000000-0000-0000-0000-00000000000c']::uuid[]) m;
insert into public.workouts (id, title, level, duration_min, category, status, source) values
  ('ec500000-0000-0000-0000-000000000001', 'Consent Workout', 'beginner', 20, 'Core', 'approved', 'own');
insert into public.partners (id, legal_name, status) values ('ec300000-0000-0000-0000-000000000001', 'Consent Partner', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('ec400000-0000-0000-0000-000000000001', 'ec300000-0000-0000-0000-000000000001', 'Consent Gym', 'Dubai', 'x', 'approved');
insert into public.check_ins (id, member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id) values
  ('ec600000-0000-0000-0000-00000000000b', 'ec000000-0000-0000-0000-00000000000b', 'ec400000-0000-0000-0000-000000000001',
   now() - interval '1 hour', 'qr', 'ec000000-0000-0000-0000-00000000000a', gen_random_uuid());
delete from auth.users where id = 'ec000000-0000-0000-0000-00000000000e';

-- 1-4. The list of versions, and what sign-up stored.
select has_table('public', 'consent_versions', 'the consent versions table exists');
select results_eq($$select consent_version, consented_at is not null from public.members where id = 'ec000000-0000-0000-0000-00000000000a'$$,
  $$values ('draft-1'::text, true)$$, 'the current version is recorded at sign-up');
select results_eq($$select consent_version, consented_at is not null from public.members where id = 'ec000000-0000-0000-0000-00000000000b'$$,
  $$values (null::text, false)$$, 'an invented version is not recorded');
select results_eq($$select consent_version, consented_at is not null from public.members where id = 'ec000000-0000-0000-0000-00000000000c'$$,
  $$values (null::text, false)$$, 'no version means no consent');

set local role authenticated;

-- 5-13. B has not agreed: no code, no workouts. Their rights still work.
select set_config('request.jwt.claims', '{"sub":"ec000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
select results_eq($$select current_version, my_version, needs_consent from public.consent_status()$$,
  $$values ('draft-1'::text, null::text, true)$$, 'consent_status says B must agree');
select throws_ok($$select * from public.issue_access_token()$$, 'P0001', 'consent_required',
  'no check-in code without consent');
select is(public.i_have_membership(), false, 'membership features are off without consent');
select is((select count(*)::int from public.workouts where id = 'ec500000-0000-0000-0000-000000000001'), 0,
  'workouts are hidden without consent');
select throws_ok($$select public.log_workout('ec500000-0000-0000-0000-000000000001')$$, 'P0001', 'not_member',
  'a workout cannot be logged without consent');
select lives_ok($$select public.my_data()$$, 'the data copy still works');
select lives_ok($$select public.report_record('visit', 'ec600000-0000-0000-0000-00000000000b', 'Not me.')$$,
  'reporting a wrong record still works');
select lives_ok($$select public.request_account_deletion()$$, 'asking for deletion still works');
select lives_ok($$select public.cancel_account_deletion()$$, 'cancelling deletion still works');

-- 14-19. B agrees, with the wrong version first.
select throws_ok($$select public.give_consent('v999-never-shown')$$, 'P0001', 'wrong_version',
  'only the current version can be agreed to');
select throws_ok($$select public.give_consent(null)$$, 'P0001', 'wrong_version', 'a missing version is refused');
select lives_ok($$select public.give_consent('draft-1')$$, 'B agrees to the current version');
select results_eq($$select needs_consent from public.consent_status()$$, $$values (false)$$,
  'B no longer needs to agree');
select isnt((select code from public.issue_access_token()), null, 'B now gets a check-in code');
select is((select count(*)::int from public.workouts where id = 'ec500000-0000-0000-0000-000000000001'), 1,
  'B now sees the workouts');

reset role;

-- 20. The agreement is logged, without the wording.
select results_eq($$select count(*)::int, bool_and(before is null and after is null) from public.audit_log
                    where action = 'consent_given' and actor_id = 'ec000000-0000-0000-0000-00000000000b'$$,
  $$values (1, true)$$, 'agreeing is logged once, without the wording');

-- 21-25. New wording: everyone must agree again.
update public.consent_versions set is_current = false where is_current;
insert into public.consent_versions (version, is_current) values ('draft-2', true);
select throws_ok($$insert into public.consent_versions (version, is_current) values ('draft-3', true)$$,
  '23505', null, 'only one version can be current');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"ec000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select results_eq($$select current_version, my_version, needs_consent from public.consent_status()$$,
  $$values ('draft-2'::text, 'draft-1'::text, true)$$, 'A must agree again to the new wording');
select throws_ok($$select * from public.issue_access_token()$$, 'P0001', 'consent_required',
  'no code until A agrees to the new wording');
select throws_ok($$select public.give_consent('draft-1')$$, 'P0001', 'wrong_version',
  'the old wording can no longer be agreed to');
select lives_ok($$select public.give_consent('draft-2')$$, 'A agrees to the new wording');

-- 26. An erased account cannot agree.
select set_config('request.jwt.claims', '{"sub":"ec000000-0000-0000-0000-00000000000e","role":"authenticated"}', true);
select throws_ok($$select public.give_consent('draft-2')$$, 'P0001', 'no_account', 'an erased account cannot agree');

reset role;

-- 27. A sign-up with the old version after new wording is not consent.
insert into auth.users (id, email, raw_user_meta_data) values
  ('ec000000-0000-0000-0000-00000000000f', 'consent-f@example.test', '{"consent_version":"draft-1"}');
select is((select consent_version from public.members where id = 'ec000000-0000-0000-0000-00000000000f'),
  null, 'an outdated version at sign-up is not recorded');

select * from finish();

rollback;
