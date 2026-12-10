-- Removes an admin's or gym owner's authenticator after a lost phone.
-- They set up a new one at their next sign-in. Run by hand by the owner.
-- Check who is asking before running it: anyone with this reset can take over
-- the account if they also know the password.
--   psql -v email=person@example.test -f supabase/seed/reset-two-step.sql

select private.reset_two_step(:'email') as authenticators_removed;
