-- Worked payout examples with exact answers, worked out by hand from the rules
-- in ADR-006 (not from the SQL). A randomised run of 500 scenarios against an
-- independent calculator found no difference; these are its trickiest cases,
-- fixed here so a change to the payout code cannot quietly alter them.
-- Three past months (January to March 2025), gyms' share 33.33%.
-- Everything is rolled back.

begin;

select plan(22);

insert into auth.users (id, email) values
  ('fb000000-0000-0000-0000-0000000000ad', 'ref-admin@example.test'),
  ('fb000000-0000-0000-0000-000000000001', 'ref-1@example.test'),
  ('fb000000-0000-0000-0000-000000000002', 'ref-2@example.test'),
  ('fb000000-0000-0000-0000-000000000003', 'ref-3@example.test'),
  ('fb000000-0000-0000-0000-000000000004', 'ref-4@example.test'),
  ('fb000000-0000-0000-0000-000000000005', 'ref-5@example.test'),
  ('fb000000-0000-0000-0000-000000000006', 'ref-6@example.test'),
  ('fb000000-0000-0000-0000-000000000007', 'ref-7@example.test'),
  ('fb000000-0000-0000-0000-000000000008', 'ref-8@example.test'),
  ('fb000000-0000-0000-0000-000000000009', 'ref-9@example.test'),
  ('fb000000-0000-0000-0000-000000000010', 'ref-10@example.test');
insert into public.admins (id) values ('fb000000-0000-0000-0000-0000000000ad');

-- Partner One has branches L1 and L2, Partner Two has L3, Partner Three has L4
-- (never visited).
insert into public.partners (id, legal_name, status) values
  ('fb300000-0000-0000-0000-000000000001', 'Ref Partner One', 'active'),
  ('fb300000-0000-0000-0000-000000000002', 'Ref Partner Two', 'active'),
  ('fb300000-0000-0000-0000-000000000003', 'Ref Partner Three', 'active');
insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
  ('fb400000-0000-0000-0000-000000000001', 'fb300000-0000-0000-0000-000000000001', 'L1', 'Dubai', '1 Ref Street', 'approved'),
  ('fb400000-0000-0000-0000-000000000002', 'fb300000-0000-0000-0000-000000000001', 'L2', 'Dubai', '2 Ref Street', 'approved'),
  ('fb400000-0000-0000-0000-000000000003', 'fb300000-0000-0000-0000-000000000002', 'L3', 'Sharjah', '3 Ref Street', 'approved'),
  ('fb400000-0000-0000-0000-000000000004', 'fb300000-0000-0000-0000-000000000003', 'L4', 'Ajman', '4 Ref Street', 'approved');

-- Member periods. S1 to S8 end in January (UAE time) except S6, which ends in
-- December. S5b and S9 end in February, S10 in March.
insert into public.subscriptions (id, member_id, amount_aed, status, period_start, period_end) values
  -- S1: 299.99, one visit at each of three gyms: leftover fils on a tie.
  ('fb500000-0000-0000-0000-000000000001', 'fb000000-0000-0000-0000-000000000001', 299.99, 'active', '2024-12-20 00:00+04', '2025-01-20 00:00+04'),
  -- S2: 0.16, more visits at L2 than L1, but L1 first.
  ('fb500000-0000-0000-0000-000000000002', 'fb000000-0000-0000-0000-000000000002', 0.16, 'active', '2025-01-01 00:00+04', '2025-01-31 00:00+04'),
  -- S3: 0.01, a share that rounds down to nothing.
  ('fb500000-0000-0000-0000-000000000003', 'fb000000-0000-0000-0000-000000000003', 0.01, 'active', '2025-01-01 00:00+04', '2025-01-31 00:00+04'),
  -- S4: 300, ends the moment January ends; UAE days, not UTC days.
  ('fb500000-0000-0000-0000-000000000004', 'fb000000-0000-0000-0000-000000000004', 300, 'active', '2025-01-01 00:00+04', '2025-02-01 00:00+04'),
  -- S5 then S5b: back-to-back periods; visits exactly on the edges.
  ('fb500000-0000-0000-0000-000000000005', 'fb000000-0000-0000-0000-000000000005', 100, 'active', '2025-01-01 00:00+04', '2025-01-15 00:00+04'),
  ('fb500000-0000-0000-0000-00000000005b', 'fb000000-0000-0000-0000-000000000005', 100, 'active', '2025-01-15 00:00+04', '2025-02-15 00:00+04'),
  -- S6: ends the moment January starts, so it belongs to December.
  ('fb500000-0000-0000-0000-000000000006', 'fb000000-0000-0000-0000-000000000006', 100, 'active', '2024-12-01 00:00+04', '2025-01-01 00:00+04'),
  -- S7: 50, marked lapsed since; a visit after it ended.
  ('fb500000-0000-0000-0000-000000000007', 'fb000000-0000-0000-0000-000000000007', 50, 'lapsed', '2025-01-01 00:00+04', '2025-01-25 00:00+04'),
  -- S8: no price at all.
  ('fb500000-0000-0000-0000-000000000008', 'fb000000-0000-0000-0000-000000000008', null, 'active', '2025-01-01 00:00+04', '2025-01-25 00:00+04'),
  -- S9: 60, February. S10: 30, March.
  ('fb500000-0000-0000-0000-000000000009', 'fb000000-0000-0000-0000-000000000009', 60, 'active', '2025-02-01 00:00+04', '2025-03-01 00:00+04'),
  ('fb500000-0000-0000-0000-000000000010', 'fb000000-0000-0000-0000-000000000010', 30, 'active', '2025-02-20 00:00+04', '2025-03-20 00:00+04');

insert into public.check_ins (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id)
select ('fb000000-0000-0000-0000-0000000000' || v.m)::uuid, ('fb400000-0000-0000-0000-00000000000' || v.l)::uuid,
       v.at::timestamptz, 'qr', 'fb000000-0000-0000-0000-0000000000ad', gen_random_uuid()
from (values
  ('01', '1', '2025-01-03 10:00+04'), ('01', '2', '2025-01-02 10:00+04'), ('01', '3', '2025-01-04 10:00+04'),
  ('02', '1', '2025-01-02 10:00+04'), ('02', '2', '2025-01-05 10:00+04'), ('02', '2', '2025-01-06 10:00+04'),
  ('03', '1', '2025-01-05 10:00+04'),
  -- 23:59 and 00:01 are two UAE days; 03:00 and 05:00 are one UAE day across UTC midnight.
  ('04', '1', '2025-01-05 23:59+04'), ('04', '1', '2025-01-06 00:01+04'),
  ('04', '3', '2025-01-07 03:00+04'), ('04', '3', '2025-01-07 05:00+04'),
  ('05', '1', '2025-01-01 00:00+04'), ('05', '3', '2025-01-15 00:00+04'),
  ('06', '1', '2024-12-10 10:00+04'),
  ('07', '3', '2025-01-10 10:00+04'), ('07', '1', '2025-01-26 10:00+04'),
  ('08', '1', '2025-01-10 10:00+04'),
  ('09', '1', '2025-02-10 10:00+04'),
  ('10', '2', '2025-03-05 10:00+04')
) as v(m, l, at);

-- A month's lines as "period:branch=amount/visits", its gym businesses as
-- "P=gross/corrections/net", and what each correction used.
create function pg_temp.lines(p_month date, p_sub text default null) returns text language sql as $$
  select coalesce(string_agg(right(m.subscription_id::text, 2) || ':L' || right(l.gym_location_id::text, 1)
         || '=' || l.amount || '/' || l.paid_visits, ' ' order by m.subscription_id, l.gym_location_id), '')
  from public.settlement_lines l
  join public.settlement_memberships m on m.id = l.membership_id
  join public.settlement_runs r on r.id = l.run_id
  where r.month = p_month and (p_sub is null or right(m.subscription_id::text, 2) = p_sub)
$$;
create function pg_temp.partners(p_month date) returns text language sql as $$
  select coalesce(string_agg('P' || right(s.partner_id::text, 1) || '=' || s.gross_amount || '/'
         || s.corrections_amount || '/' || s.net_amount, ' ' order by s.partner_id), '')
  from public.settlements s join public.settlement_runs r on r.id = s.run_id
  where r.month = p_month
$$;
create function pg_temp.corrections(p_month date) returns text language sql as $$
  select coalesce(string_agg('C' || right(c.correction_id::text, 1) || '=' || c.amount, ' ' order by c.correction_id), '')
  from public.settlement_correction_lines c join public.settlement_runs r on r.id = c.run_id
  where r.month = p_month
$$;
create function pg_temp.everything(p_month date) returns text language sql as $$
  select pg_temp.lines(p_month) || ' | ' || pg_temp.partners(p_month) || ' | ' || pg_temp.corrections(p_month)
$$;

-- January, as an administrator with two-step sign-in.
select set_config('request.jwt.claims', '{"sub":"fb000000-0000-0000-0000-0000000000ad","role":"authenticated","aal":"aal2"}', true);
set local role authenticated;
select public.admin_set_gym_share(33.33);
select public.admin_calculate_settlement('2025-01-01');
reset role;

-- 1. Seven periods ended in January; S6 (ended as January began) is not one.
select is((select string_agg(right(m.subscription_id::text, 2), ',' order by m.subscription_id)
           from public.settlement_memberships m join public.settlement_runs r on r.id = m.run_id
           where r.month = '2025-01-01'),
  '01,02,03,04,05,07,08', 'January counts the seven periods that ended in it, not the one that ended as it began');

-- 2. 299.99 x 33.33% = 99.98. Three gyms, one visit each: 33.32 each and two
-- leftover fils to the earliest visit (L2, 2 January).
select is(pg_temp.lines('2025-01-01', '01'), '01:L1=33.32/1 01:L2=33.34/1 01:L3=33.32/1',
  'a tie gives the leftover fils to the gym visited first');

-- 3. 0.16 x 33.33% = 0.05. L2 has 2 visits, L1 has 1 but was first: 0.03 and
-- 0.01, and the leftover fils goes to L2.
select is(pg_temp.lines('2025-01-01', '02'), '02:L1=0.01/1 02:L2=0.04/2',
  'the leftover fils goes to the gym with most visits, even if another was first');

-- 4. 0.01 x 33.33% rounds down to nothing: counted, but no lines.
select is((select m.gym_share || '/' || m.paid_visits || '/' || pg_temp.lines('2025-01-01', '03')
           from public.settlement_memberships m where m.subscription_id = 'fb500000-0000-0000-0000-000000000003'),
  '0.00/1/', 'a share that rounds down to nothing pays no gym');

-- 5. 300 x 33.33% = 99.99. L1 on two UAE days (23:59 and 00:01), L3 on one
-- (03:00 and 05:00 the same UAE day, either side of UTC midnight).
select is(pg_temp.lines('2025-01-01', '04'), '04:L1=66.66/2 04:L3=33.33/1',
  'visits are counted per UAE day, and a period ending as the month ends belongs to it');

-- 6. A visit exactly at the start counts; one exactly at the end belongs to
-- the next period.
select is(pg_temp.lines('2025-01-01', '05'), '05:L1=33.33/1',
  'a visit at the start of a period counts, one at its end does not');

-- 7. A period marked lapsed later is still shared; a visit after it is not.
select is(pg_temp.lines('2025-01-01', '07'), '07:L3=16.66/1',
  'a lapsed period is still shared, and a visit after it ended is not paid');

-- 8. No price: nothing to share.
select is((select m.amount_aed || '/' || m.gym_share || '/' || pg_temp.lines('2025-01-01', '08')
           from public.settlement_memberships m where m.subscription_id = 'fb500000-0000-0000-0000-000000000008'),
  '0.00/0.00/', 'a period with no price pays nothing');

-- 9. Every period's lines add up exactly to its share.
select is((select count(*)::int from public.settlement_memberships m
           where m.run_id = (select id from public.settlement_runs where month = '2025-01-01')
             and exists (select 1 from public.settlement_lines l where l.membership_id = m.id)
             and m.gym_share <> (select sum(l.amount) from public.settlement_lines l where l.membership_id = m.id)),
  0, 'every period''s lines add up to its share');

-- 10. Each gym business gets its branches' total.
select is(pg_temp.partners('2025-01-01'), 'P1=166.70/0.00/166.70 P2=83.31/0.00/83.31',
  'January pays Partner One 166.70 and Partner Two 83.31');

-- 11. Calculating again gives the same result.
create temporary table ref_jan on commit drop as select pg_temp.everything('2025-01-01') as v;
set local role authenticated;
select public.admin_calculate_settlement('2025-01-01');
reset role;
select is(pg_temp.everything('2025-01-01'), (select v from ref_jan), 'calculating January again gives the same result');

select set_config('ref.run', (select id::text from public.settlement_runs where month = '2025-01-01'), true);
set local role authenticated;
select public.admin_approve_settlement(current_setting('ref.run')::uuid);
reset role;

-- Corrections to January, entered after it was approved. Entered directly so
-- each has its own time; the order they are used in depends on it.
-- C1: +5.00 to Partner Three, which has nothing in February.
-- C2: -50.00 to Partner One, more than it is owed. C3: +2.00 to Partner One,
-- entered after C2. C4: -1.00 to Partner Two, withdrawn.
insert into public.settlement_corrections (id, partner_id, corrects_month, amount, reason, created_by, created_at, withdrawn_at, withdraw_reason) values
  ('fb600000-0000-0000-0000-000000000001', 'fb300000-0000-0000-0000-000000000003', '2025-01-01', 5.00, 'Missed visit', 'fb000000-0000-0000-0000-0000000000ad', '2025-02-03 09:00+04', null, null),
  ('fb600000-0000-0000-0000-000000000002', 'fb300000-0000-0000-0000-000000000001', '2025-01-01', -50.00, 'Paid twice', 'fb000000-0000-0000-0000-0000000000ad', '2025-02-03 10:00+04', null, null),
  ('fb600000-0000-0000-0000-000000000003', 'fb300000-0000-0000-0000-000000000001', '2025-01-01', 2.00, 'Missed visit', 'fb000000-0000-0000-0000-0000000000ad', '2025-02-03 11:00+04', null, null),
  ('fb600000-0000-0000-0000-000000000004', 'fb300000-0000-0000-0000-000000000002', '2025-01-01', -1.00, 'Typed wrongly', 'fb000000-0000-0000-0000-0000000000ad', '2025-02-03 12:00+04', '2025-02-04 09:00+04', 'Entered by mistake');

set local role authenticated;
select public.admin_calculate_settlement('2025-02-01');
reset role;

-- 12. S5b gets the visit made exactly as S5 ended; S9 is 60 x 33.33% = 19.99.
select is(pg_temp.lines('2025-02-01'), '09:L1=19.99/1 5b:L3=33.33/1',
  'February shares S5b (with the visit at the edge) and S9');

-- 13. Partner One: 19.99, plus 2.00 first, then 21.99 of the 50.00 deduction,
-- so 0.00. Partner Two: the withdrawn correction is ignored. Partner Three:
-- the 5.00 addition alone.
select is(pg_temp.partners('2025-02-01'), 'P1=19.99/-19.99/0.00 P2=33.33/0.00/33.33 P3=0.00/5.00/5.00',
  'additions come first, a deduction stops at zero, and a gym owed nothing still gets an addition');

-- 14. What each correction used in February.
select is(pg_temp.corrections('2025-02-01'), 'C1=5.00 C2=-21.99 C3=2.00',
  'February uses all of C1 and C3, part of C2, and nothing of the withdrawn C4');

select set_config('ref.run', (select id::text from public.settlement_runs where month = '2025-02-01'), true);
set local role authenticated;
select public.admin_approve_settlement(current_setting('ref.run')::uuid);
reset role;
create temporary table ref_feb on commit drop as select pg_temp.everything('2025-02-01') as v;

-- C5: +1.00 to Partner One for February, entered after C2.
insert into public.settlement_corrections (id, partner_id, corrects_month, amount, reason, created_by, created_at) values
  ('fb600000-0000-0000-0000-000000000005', 'fb300000-0000-0000-0000-000000000001', '2025-02-01', 1.00, 'Missed visit', 'fb000000-0000-0000-0000-0000000000ad', '2025-03-05 09:00+04');

set local role authenticated;
select public.admin_calculate_settlement('2025-03-01');
reset role;

-- 15. S10 is 30 x 33.33% = 9.99.
select is(pg_temp.lines('2025-03-01'), '10:L2=9.99/1', 'March shares S10');

-- 16. Partner One: 9.99, plus C5 first, then 10.99 more of C2: 0.00.
select is(pg_temp.partners('2025-03-01'), 'P1=9.99/-9.99/0.00',
  'a newer addition still comes before an older deduction');

-- 17.
select is(pg_temp.corrections('2025-03-01'), 'C2=-10.99 C5=1.00', 'March uses C5 and 10.99 more of C2');

-- 18. 17.02 of the deduction is still waiting.
select is((select -50.00 - sum(amount) from public.settlement_correction_lines
           where correction_id = 'fb600000-0000-0000-0000-000000000002'),
  -17.02, 'the rest of the deduction waits for a later month');

select set_config('ref.run', (select id::text from public.settlement_runs where month = '2025-03-01'), true);
set local role authenticated;
select public.admin_approve_settlement(current_setting('ref.run')::uuid);
reset role;

-- 19-20. Approved months never change.
select is(pg_temp.everything('2025-01-01'), (select v from ref_jan), 'January is unchanged after February and March');
select is(pg_temp.everything('2025-02-01'), (select v from ref_feb), 'February is unchanged after March');

-- 21. Nothing is ever negative.
select is((select count(*)::int from public.settlements s join public.settlement_runs r on r.id = s.run_id
           where r.month between '2025-01-01' and '2025-03-01' and (s.net_amount < 0 or s.gross_amount < 0)),
  0, 'no gym business is ever owed less than nothing');

-- 22. All three months are approved.
select is((select string_agg(status, ',' order by month) from public.settlement_runs
           where month between '2025-01-01' and '2025-03-01'),
  'approved,approved,approved', 'all three months are approved');

select * from finish();

rollback;
