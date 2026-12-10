-- LOCAL TESTING ONLY. Gives one test account a 30 day membership, with no payment.
-- Never run this against a staging or production database.
--
-- Run it with psql, passing the account's email:
--   psql -v email=you@example.test -f supabase/seed/give-test-membership.sql

insert into public.subscriptions (member_id, plan_id, status, period_start, period_end)
select m.id, p.id, 'active', now(), now() + interval '30 days'
from public.members m
cross join lateral (
  select id from public.plans where is_active order by created_at limit 1
) p
where m.email = :'email' and m.deleted_at is null;
