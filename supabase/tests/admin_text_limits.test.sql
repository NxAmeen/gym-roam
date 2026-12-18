-- Administrator text has a length limit, held by the database: every limit
-- accepts its maximum and refuses one character more. The reasons for
-- cancelling a payout and withdrawing a correction also refuse bank account
-- numbers and over-long text. Made-up rows only. Everything is rolled back.

begin;

select plan(32);

insert into auth.users (id, email) values ('ed000000-0000-0000-0000-0000000000ad', 'limits-admin@example.test');
insert into public.admins (id) values ('ed000000-0000-0000-0000-0000000000ad');

insert into public.partners (id, legal_name, status) values ('ed300000-0000-0000-0000-000000000001', 'Limits Partner', 'active');
insert into public.partner_private (partner_id, trade_licence_number, contact_name, contact_email) values
  ('ed300000-0000-0000-0000-000000000001', 'L-1', 'Limits Contact', 'limits@example.test');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('ed400000-0000-0000-0000-000000000001', 'ed300000-0000-0000-0000-000000000001', 'Limits Gym', 'Dubai', 'x', 'approved');
insert into public.workouts (id, title, level, duration_min, category, status, source) values
  ('ed500000-0000-0000-0000-000000000001', 'Limits Workout', 'beginner', 20, 'Core', 'pending', 'own');
insert into public.workout_exercises (workout_id, position, name, sets, reps) values
  ('ed500000-0000-0000-0000-000000000001', 1, 'Plank', 3, '20 seconds');
insert into public.programs (id, title, level, weeks, status, source) values
  ('ed600000-0000-0000-0000-000000000001', 'Limits Program', 'beginner', 1, 'pending', 'own');

-- 1-24. Each limit accepts its maximum and refuses one more.
select lives_ok($$update public.partners set legal_name = repeat('a', 200) where id = 'ed300000-0000-0000-0000-000000000001'$$, 'a 200-character business name is accepted');
select throws_ok($$update public.partners set legal_name = repeat('a', 201) where id = 'ed300000-0000-0000-0000-000000000001'$$, '23514', null, 'a 201-character business name is refused');
select lives_ok($$update public.gym_locations set name = repeat('a', 100) where id = 'ed400000-0000-0000-0000-000000000001'$$, 'a 100-character branch name is accepted');
select throws_ok($$update public.gym_locations set name = repeat('a', 101) where id = 'ed400000-0000-0000-0000-000000000001'$$, '23514', null, 'a 101-character branch name is refused');
select lives_ok($$update public.gym_locations set address = repeat('a', 300) where id = 'ed400000-0000-0000-0000-000000000001'$$, 'a 300-character address is accepted');
select throws_ok($$update public.gym_locations set address = repeat('a', 301) where id = 'ed400000-0000-0000-0000-000000000001'$$, '23514', null, 'a 301-character address is refused');
select lives_ok($$update public.partner_private set contact_name = repeat('a', 100) where partner_id = 'ed300000-0000-0000-0000-000000000001'$$, 'a 100-character contact name is accepted');
select throws_ok($$update public.partner_private set contact_name = repeat('a', 101) where partner_id = 'ed300000-0000-0000-0000-000000000001'$$, '23514', null, 'a 101-character contact name is refused');
select lives_ok($$update public.partner_private set contact_email = repeat('a', 254) where partner_id = 'ed300000-0000-0000-0000-000000000001'$$, 'a 254-character contact email is accepted');
select throws_ok($$update public.partner_private set contact_email = repeat('a', 255) where partner_id = 'ed300000-0000-0000-0000-000000000001'$$, '23514', null, 'a 255-character contact email is refused');
select lives_ok($$update public.partner_private set contact_phone = repeat('1', 30) where partner_id = 'ed300000-0000-0000-0000-000000000001'$$, 'a 30-character contact phone is accepted');
select throws_ok($$update public.partner_private set contact_phone = repeat('1', 31) where partner_id = 'ed300000-0000-0000-0000-000000000001'$$, '23514', null, 'a 31-character contact phone is refused');
select lives_ok($$update public.partner_private set trade_licence_number = repeat('a', 50) where partner_id = 'ed300000-0000-0000-0000-000000000001'$$, 'a 50-character licence number is accepted');
select throws_ok($$update public.partner_private set trade_licence_number = repeat('a', 51) where partner_id = 'ed300000-0000-0000-0000-000000000001'$$, '23514', null, 'a 51-character licence number is refused');
select lives_ok($$update public.workouts set title = repeat('a', 100) where id = 'ed500000-0000-0000-0000-000000000001'$$, 'a 100-character workout title is accepted');
select throws_ok($$update public.workouts set title = repeat('a', 101) where id = 'ed500000-0000-0000-0000-000000000001'$$, '23514', null, 'a 101-character workout title is refused');
select lives_ok($$update public.workouts set category = repeat('a', 50) where id = 'ed500000-0000-0000-0000-000000000001'$$, 'a 50-character category is accepted');
select throws_ok($$update public.workouts set category = repeat('a', 51) where id = 'ed500000-0000-0000-0000-000000000001'$$, '23514', null, 'a 51-character category is refused');
select lives_ok($$update public.programs set title = repeat('a', 100) where id = 'ed600000-0000-0000-0000-000000000001'$$, 'a 100-character program title is accepted');
select throws_ok($$update public.programs set title = repeat('a', 101) where id = 'ed600000-0000-0000-0000-000000000001'$$, '23514', null, 'a 101-character program title is refused');
select lives_ok($$update public.workout_exercises set name = repeat('a', 100) where workout_id = 'ed500000-0000-0000-0000-000000000001'$$, 'a 100-character exercise name is accepted');
select throws_ok($$update public.workout_exercises set name = repeat('a', 101) where workout_id = 'ed500000-0000-0000-0000-000000000001'$$, '23514', null, 'a 101-character exercise name is refused');
select lives_ok($$update public.workout_exercises set reps = repeat('1', 50) where workout_id = 'ed500000-0000-0000-0000-000000000001'$$, '50-character reps are accepted');
select throws_ok($$update public.workout_exercises set reps = repeat('1', 51) where workout_id = 'ed500000-0000-0000-0000-000000000001'$$, '23514', null, '51-character reps are refused');

-- 25-32. The two reasons: no account numbers, at most 200 characters, and an
-- ordinary reason still gets as far as looking the record up.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"ed000000-0000-0000-0000-0000000000ad","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$select public.admin_cancel_payout(gen_random_uuid(), 'Refunded to GB82 WEST 1234 5698 7654 32')$$,
  'P0001', 'looks_like_iban', 'cancelling a payout refuses an account number');
select throws_ok($$select public.admin_withdraw_correction(gen_random_uuid(), 'Pay back to DE89 3704 0044 0532 0130 00')$$,
  'P0001', 'looks_like_iban', 'withdrawing a correction refuses an account number');
select throws_ok($$select public.admin_cancel_payout(gen_random_uuid(), repeat('a', 201))$$,
  'P0001', 'invalid_reason', 'cancelling a payout refuses a 201-character reason');
select throws_ok($$select public.admin_withdraw_correction(gen_random_uuid(), repeat('a', 201))$$,
  'P0001', 'invalid_reason', 'withdrawing a correction refuses a 201-character reason');
select throws_ok($$select public.admin_cancel_payout(gen_random_uuid(), 'Typed the wrong amount')$$,
  'P0001', 'not_found', 'an ordinary reason reaches the lookup');
select throws_ok($$select public.admin_withdraw_correction(gen_random_uuid(), 'Entered twice')$$,
  'P0001', 'not_found', 'an ordinary reason reaches the lookup (correction)');
select throws_ok($$select public.admin_cancel_payout(gen_random_uuid(), '   ')$$,
  'P0001', 'reason_required', 'an empty reason is still refused (payout)');
select throws_ok($$select public.admin_withdraw_correction(gen_random_uuid(), '   ')$$,
  'P0001', 'reason_required', 'an empty reason is still refused (correction)');

select * from finish();

rollback;
