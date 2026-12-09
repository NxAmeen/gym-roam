-- members.email is a copy of the sign-in email in auth.users.
-- Clients must not change it, or the two would stop matching.

revoke update (email) on public.members from authenticated;
