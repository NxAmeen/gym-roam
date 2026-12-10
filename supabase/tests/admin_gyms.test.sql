-- Administrators add and approve gyms. Nobody else can, whatever they call.
-- Uses made-up rows only. Everything runs in a transaction and is rolled back.

begin;

select plan(28);

-- A: administrator. M: ordinary member.
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-0000000000aa', 'admin-a@example.test'),
  ('a0000000-0000-0000-0000-0000000000bb', 'admin-m@example.test');
insert into public.admins (id) values ('a0000000-0000-0000-0000-0000000000aa');

-- 1. Signed-out users cannot even call the actions.
select ok(not has_function_privilege('anon', 'public.admin_add_partner(text)', 'execute'),
  'anon cannot add a gym business');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-0000000000bb","role":"authenticated","aal":"aal2"}', true);

-- 2-13. A member is not an administrator and can do none of it.
select is(public.am_i_admin(), false, 'a member is not an admin');
select throws_ok($$select public.admin_add_partner('Fake')$$,
  '42501', 'not_admin', 'a member cannot add a business');
select throws_ok($$select * from public.admin_list_partners()$$,
  '42501', 'not_admin', 'a member cannot list businesses');
select throws_ok($$select * from public.admin_list_locations()$$,
  '42501', 'not_admin', 'a member cannot list all branches');
select throws_ok($$select public.admin_set_partner_status(gen_random_uuid(), 'active')$$,
  '42501', 'not_admin', 'a member cannot activate a business');
select throws_ok($$select public.admin_save_partner_details(gen_random_uuid(), 'L', 'N', 'e@example.test', null)$$,
  '42501', 'not_admin', 'a member cannot save business details');
select throws_ok($$select public.admin_add_location(gen_random_uuid(), 'Gym', 'Dubai', 'Street')$$,
  '42501', 'not_admin', 'a member cannot add a branch');
select throws_ok($$select public.admin_set_location_status(gen_random_uuid(), 'approved')$$,
  '42501', 'not_admin', 'a member cannot approve a branch');
select throws_ok($$insert into public.admins (id) values ('a0000000-0000-0000-0000-0000000000bb')$$,
  '42501', null, 'a member cannot make themselves an admin');
select throws_ok($$select * from public.admins$$,
  '42501', null, 'a member cannot see who the admins are');
select throws_ok($$select * from public.partner_private$$,
  '42501', null, 'a member cannot read licence or contact details');
select throws_ok($$select legal_name from public.partners$$,
  '42501', null, 'a member still cannot read businesses');

-- 14. The administrator is recognised.
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-0000000000aa","role":"authenticated","aal":"aal2"}', true);
select is(public.am_i_admin(), true, 'an admin is recognised');

-- 15-16. A new business starts as pending, and needs a name.
select set_config('test.partner', public.admin_add_partner('  Test Fitness  ')::text, true);
select results_eq(
  $$select legal_name, status from public.admin_list_partners()
      where id = current_setting('test.partner')::uuid$$,
  $$values ('Test Fitness'::text, 'pending'::text)$$,
  'a new business is pending');
select throws_ok($$select public.admin_add_partner('   ')$$,
  'P0001', 'name_required', 'a blank name is refused');

-- 17-20. It cannot be activated without a licence and a way to reach a person.
select throws_ok(
  $$select public.admin_set_partner_status(current_setting('test.partner')::uuid, 'active')$$,
  'P0001', 'details_required', 'no details, no activation');
select throws_ok(
  $$select public.admin_save_partner_details(current_setting('test.partner')::uuid, 'LIC-1', 'Contact', ' ', null)$$,
  'P0001', 'details_required', 'a contact needs an email or a phone');
select public.admin_save_partner_details(
  current_setting('test.partner')::uuid, 'LIC-1', 'Contact Person', 'contact@example.test', null);
select results_eq(
  $$select trade_licence_number, contact_name, contact_email from public.admin_list_partners()
      where id = current_setting('test.partner')::uuid$$,
  $$values ('LIC-1'::text, 'Contact Person'::text, 'contact@example.test'::text)$$,
  'an admin can read the saved details');
select public.admin_set_partner_status(current_setting('test.partner')::uuid, 'active');
select is(
  (select status from public.admin_list_partners() where id = current_setting('test.partner')::uuid),
  'active', 'with details it can be activated');

-- 21-24. A branch is hidden from members until approved, and again when the business is suspended.
select set_config('test.location', public.admin_add_location(
  current_setting('test.partner')::uuid, 'Test Branch', 'Dubai', '1 Test Street')::text, true);
select is(
  (select status from public.admin_list_locations() where id = current_setting('test.location')::uuid),
  'pending', 'a new branch is pending');
select is(
  (select count(*)::int from public.gym_locations where id = current_setting('test.location')::uuid),
  0, 'a pending branch is not visible');
select public.admin_set_location_status(current_setting('test.location')::uuid, 'approved');
select is(
  (select count(*)::int from public.gym_locations where id = current_setting('test.location')::uuid),
  1, 'an approved branch is visible');
select public.admin_set_partner_status(current_setting('test.partner')::uuid, 'suspended');
select is(
  (select count(*)::int from public.gym_locations where id = current_setting('test.location')::uuid),
  0, 'suspending the business hides its branches');

-- 25-26. Bad input is refused.
select throws_ok(
  $$select public.admin_set_partner_status(current_setting('test.partner')::uuid, 'closed')$$,
  '23514', null, 'an unknown status is refused');
select throws_ok(
  $$select public.admin_set_location_status(gen_random_uuid(), 'approved')$$,
  'P0001', 'not_found', 'an unknown branch is refused');

-- 27-28. Changes are logged with who made them, without licence or contact values.
reset role;
select is(
  (select count(*)::int from public.audit_log
     where actor_id = 'a0000000-0000-0000-0000-0000000000aa'
       and entity = 'gym_locations' and entity_id = current_setting('test.location')::uuid),
  2, 'adding and approving a branch are logged');
select is(
  (select count(*)::int from public.audit_log
     where action = 'partner_details_changed' and entity_id = current_setting('test.partner')::uuid
       and before is null and after is null),
  1, 'a details change is logged without the details');

select * from finish();

rollback;
