-- Gym owners see visit counts and times for their own business only, and never
-- who the members are. Uses made-up rows only. Everything is rolled back.

begin;

select plan(28);

-- 1: owner of business One. 2: owner of business Two. M: member.
-- S: front-desk staff at One. A: administrator.
insert into auth.users (id, email) values
  ('b2000000-0000-0000-0000-000000000001', 'owner-one@example.test'),
  ('b2000000-0000-0000-0000-000000000002', 'owner-two@example.test'),
  ('b2000000-0000-0000-0000-00000000000e', 'owner-m@example.test'),
  ('b2000000-0000-0000-0000-00000000000f', 'owner-s@example.test'),
  ('b2000000-0000-0000-0000-00000000000a', 'owner-a@example.test');
insert into public.admins (id) values ('b2000000-0000-0000-0000-00000000000a');

insert into public.partners (id, legal_name, status) values
  ('b3000000-0000-0000-0000-000000000001', 'Owner Test One', 'active'),
  ('b3000000-0000-0000-0000-000000000002', 'Owner Test Two', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('b4000000-0000-0000-0000-000000000001', 'b3000000-0000-0000-0000-000000000001', 'One Marina', 'Dubai', '1 Test Street', 'approved'),
  ('b4000000-0000-0000-0000-000000000002', 'b3000000-0000-0000-0000-000000000001', 'One Pending', 'Dubai', '2 Test Street', 'pending'),
  ('b4000000-0000-0000-0000-000000000003', 'b3000000-0000-0000-0000-000000000002', 'Two Corniche', 'Abu Dhabi', '3 Test Street', 'approved');
insert into public.gym_staff (user_id, gym_location_id) values
  ('b2000000-0000-0000-0000-00000000000f', 'b4000000-0000-0000-0000-000000000001');

-- UAE time is UTC+4. The third visit at One Marina is 01:00 on 6 January there.
insert into public.check_ins (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id) values
  ('b2000000-0000-0000-0000-00000000000e', 'b4000000-0000-0000-0000-000000000001', '2027-01-05 06:00+00', 'qr', 'b2000000-0000-0000-0000-00000000000f', gen_random_uuid()),
  ('b2000000-0000-0000-0000-00000000000e', 'b4000000-0000-0000-0000-000000000001', '2027-01-05 19:30+00', 'qr', 'b2000000-0000-0000-0000-00000000000f', gen_random_uuid()),
  ('b2000000-0000-0000-0000-00000000000e', 'b4000000-0000-0000-0000-000000000001', '2027-01-05 21:00+00', 'short_code', 'b2000000-0000-0000-0000-00000000000f', gen_random_uuid()),
  ('b2000000-0000-0000-0000-00000000000e', 'b4000000-0000-0000-0000-000000000003', '2027-01-05 08:00+00', 'qr', 'b2000000-0000-0000-0000-00000000000f', gen_random_uuid());

-- 1-2. Signed-out users cannot call anything.
select ok(not has_function_privilege('anon', 'public.owner_visit_counts(date, date)', 'execute'),
  'anon cannot read visit counts');
select ok(not has_function_privilege('anon', 'public.admin_add_owner(uuid, text)', 'execute'),
  'anon cannot add an owner');

set local role authenticated;

-- 3-8. A member is not an owner and gets nothing.
select set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-00000000000e","role":"authenticated","aal":"aal2"}', true);
select is(public.am_i_owner(), false, 'a member is not an owner');
select throws_ok($$select * from public.owner_list_locations()$$,
  '42501', 'not_owner', 'a member cannot list a business''s branches');
select throws_ok($$select * from public.owner_visit_counts('2027-01-01', '2027-01-31')$$,
  '42501', 'not_owner', 'a member cannot read visit counts');
select throws_ok($$select * from public.owner_visit_times('b4000000-0000-0000-0000-000000000001', '2027-01-05')$$,
  '42501', 'not_owner', 'a member cannot read visit times');
select throws_ok($$select * from public.partner_owners$$,
  '42501', null, 'a member cannot see who owns what');
select throws_ok($$select public.admin_add_owner('b3000000-0000-0000-0000-000000000001', 'owner-m@example.test')$$,
  '42501', 'not_admin', 'a member cannot make themselves an owner');

-- 9. Front-desk staff are not owners either.
select set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-00000000000f","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$select * from public.owner_visit_counts('2027-01-01', '2027-01-31')$$,
  '42501', 'not_owner', 'front-desk staff cannot read visit counts');

-- 10-14. The administrator links owners by email.
select set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select lives_ok(
  $$select public.admin_add_owner('b3000000-0000-0000-0000-000000000001', '  Owner-One@Example.test ')$$,
  'an admin adds an owner by email, ignoring case and spaces');
select throws_ok(
  $$select public.admin_add_owner('b3000000-0000-0000-0000-000000000001', 'nobody@example.test')$$,
  'P0001', 'account_not_found', 'an unknown email is refused');
select throws_ok(
  $$select public.admin_add_owner(gen_random_uuid(), 'owner-one@example.test')$$,
  'P0001', 'not_found', 'an unknown business is refused');
select lives_ok(
  $$select public.admin_add_owner('b3000000-0000-0000-0000-000000000001', 'owner-one@example.test')$$,
  'adding the same owner twice is harmless');
select results_eq(
  $$select partner_id, email from public.admin_list_owners()
      where partner_id = 'b3000000-0000-0000-0000-000000000001'$$,
  $$values ('b3000000-0000-0000-0000-000000000001'::uuid, 'owner-one@example.test'::text)$$,
  'the admin sees one owner for the business');
select public.admin_add_owner('b3000000-0000-0000-0000-000000000002', 'owner-two@example.test');

-- 15-23. Owner One sees their own business only.
select set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select is(public.am_i_owner(), true, 'an owner is recognised');
select results_eq(
  $$select name, status from public.owner_list_locations()$$,
  $$values ('One Marina'::text, 'approved'::text), ('One Pending'::text, 'pending'::text)$$,
  'an owner sees all their branches and no others');
select results_eq(
  $$select gym_location_id, day, visits from public.owner_visit_counts('2027-01-05', '2027-01-06')$$,
  $$values ('b4000000-0000-0000-0000-000000000001'::uuid, '2027-01-05'::date, 2),
           ('b4000000-0000-0000-0000-000000000001'::uuid, '2027-01-06'::date, 1)$$,
  'visits are counted per branch per day in UAE time');
select is(
  (select count(*)::int from public.owner_visit_times('b4000000-0000-0000-0000-000000000001', '2027-01-05')),
  2, 'an owner sees the times of a day''s visits');
select throws_ok(
  $$select * from public.owner_visit_times('b4000000-0000-0000-0000-000000000003', '2027-01-05')$$,
  'P0001', 'not_found', 'an owner cannot read another business''s branch');
select throws_ok($$select * from public.owner_visit_counts('2027-01-31', '2027-01-01')$$,
  'P0001', 'bad_range', 'a reversed range is refused');
select throws_ok($$select * from public.owner_visit_counts('2027-01-01', '2027-06-01')$$,
  'P0001', 'bad_range', 'more than 92 days is refused');
select is(pg_get_function_result('public.owner_visit_counts(date, date)'::regprocedure),
  'TABLE(gym_location_id uuid, day date, visits integer)',
  'counts carry no member details');
select is(pg_get_function_result('public.owner_visit_times(uuid, date)'::regprocedure),
  'TABLE(checked_in_at timestamp with time zone)',
  'times carry no member details');

-- 24. Owner Two sees only their own visits.
select set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select results_eq(
  $$select gym_location_id, day, visits from public.owner_visit_counts('2027-01-05', '2027-01-06')$$,
  $$values ('b4000000-0000-0000-0000-000000000003'::uuid, '2027-01-05'::date, 1)$$,
  'another owner sees only their own visits');

-- 25. A suspended business still sees its past visits.
reset role;
update public.partners set status = 'suspended' where id = 'b3000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.owner_visit_counts('2027-01-05', '2027-01-06')), 2,
  'a suspended business keeps read-only history');

-- 26. Removing the link ends access.
select set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal2"}', true);
select public.admin_remove_owner('b3000000-0000-0000-0000-000000000001', 'b2000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select is(public.am_i_owner(), false, 'a removed owner is no longer an owner');

-- 27-28. Adding and removing owners is logged.
reset role;
select ok(exists (select 1 from public.audit_log where entity = 'partner_owners' and action = 'INSERT'),
  'adding an owner is logged');
select ok(exists (select 1 from public.audit_log where entity = 'partner_owners' and action = 'DELETE'),
  'removing an owner is logged');

select * from finish();

rollback;
