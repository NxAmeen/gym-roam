-- Admin and owner actions need the code step (aal2) in the current sign-in.
-- Members are unaffected. Uses made-up rows only. Everything is rolled back.

begin;

select plan(18);

-- A: administrator. O: owner. M: member.
insert into auth.users (id, email) values
  ('c5000000-0000-0000-0000-00000000000a', 'two-step-a@example.test'),
  ('c5000000-0000-0000-0000-00000000000b', 'two-step-o@example.test'),
  ('c5000000-0000-0000-0000-00000000000c', 'two-step-m@example.test');
insert into public.admins (id) values ('c5000000-0000-0000-0000-00000000000a');
insert into public.partners (id, legal_name) values
  ('c6000000-0000-0000-0000-000000000001', 'Two Step Fitness');
insert into public.partner_owners (user_id, partner_id) values
  ('c5000000-0000-0000-0000-00000000000b', 'c6000000-0000-0000-0000-000000000001');
insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at) values
  (gen_random_uuid(), 'c5000000-0000-0000-0000-00000000000b', 'Test phone', 'totp', 'verified', now(), now());

set local role authenticated;

-- 1-5. An administrator with only a password.
select set_config('request.jwt.claims', '{"sub":"c5000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal1"}', true);
select is(public.am_i_admin(), true, 'the page can still tell an admin apart before the code step');
select throws_ok($$select * from public.admin_list_partners()$$,
  '42501', 'second_step_required', 'an admin without the code step cannot list businesses');
select throws_ok($$select * from public.admin_list_workouts()$$,
  '42501', 'second_step_required', 'an admin without the code step cannot list workouts');
select throws_ok($$select public.admin_add_owner('c6000000-0000-0000-0000-000000000001', 'two-step-m@example.test')$$,
  '42501', 'second_step_required', 'an admin without the code step cannot add an owner');
select set_config('request.jwt.claims', '{"sub":"c5000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select throws_ok($$select * from public.admin_list_partners()$$,
  '42501', 'second_step_required', 'a sign-in that does not say is treated as password only');

-- 6. After the code step.
select set_config('request.jwt.claims', '{"sub":"c5000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$select * from public.admin_list_partners()$$,
  'an admin with the code step gets through');

-- 7-11. An owner, before and after the code step.
select set_config('request.jwt.claims', '{"sub":"c5000000-0000-0000-0000-00000000000b","role":"authenticated","aal":"aal1"}', true);
select is(public.am_i_owner(), true, 'the page can still tell an owner apart before the code step');
select throws_ok($$select * from public.owner_list_locations()$$,
  '42501', 'second_step_required', 'an owner without the code step cannot list branches');
select throws_ok($$select * from public.owner_visit_counts('2027-01-01', '2027-01-31')$$,
  '42501', 'second_step_required', 'an owner without the code step cannot read counts');
select throws_ok($$select * from public.owner_visit_times(gen_random_uuid(), '2027-01-05')$$,
  '42501', 'second_step_required', 'an owner without the code step cannot read times');
select set_config('request.jwt.claims', '{"sub":"c5000000-0000-0000-0000-00000000000b","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$select * from public.owner_list_locations()$$,
  'an owner with the code step gets through');

-- 12-13. The code step grants no rights by itself, and members need none.
select set_config('request.jwt.claims', '{"sub":"c5000000-0000-0000-0000-00000000000c","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$select * from public.admin_list_partners()$$,
  '42501', 'not_admin', 'a member with a code step is still not an admin');
select set_config('request.jwt.claims', '{"sub":"c5000000-0000-0000-0000-00000000000c","role":"authenticated","aal":"aal1"}', true);
select lives_ok($$select * from public.my_membership()$$,
  'members use the app with a password only');

-- 14-18. The hand-run reset after a lost phone.
select ok(not has_function_privilege('authenticated', 'private.reset_two_step(text)', 'execute'),
  'no signed-in user can reset two-step sign-in');
reset role;
select is(private.reset_two_step('  Two-Step-O@example.test '), 1,
  'the reset removes the authenticator, ignoring case and spaces');
select is((select count(*)::int from auth.mfa_factors
             where user_id = 'c5000000-0000-0000-0000-00000000000b'), 0,
  'nothing is left to sign in with');
select ok(exists (select 1 from public.audit_log
                    where action = 'two_step_reset'
                      and entity_id = 'c5000000-0000-0000-0000-00000000000b'),
  'the reset is logged');
select throws_ok($$select private.reset_two_step('nobody@example.test')$$,
  'P0001', 'account_not_found', 'an unknown email is refused');

select * from finish();

rollback;
