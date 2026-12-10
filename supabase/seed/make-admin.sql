-- Makes an existing account an administrator. Run by hand by the owner.
-- Create the account first (for example in the app), then run:
--   psql -v email=you@example.test -f supabase/seed/make-admin.sql

insert into public.admins (id)
select id from auth.users where email = :'email'
on conflict (id) do nothing;
