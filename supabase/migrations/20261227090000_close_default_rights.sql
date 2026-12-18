-- New tables, functions and sequences start closed.
--
-- Supabase's defaults gave signed-out (anon) and signed-in (authenticated)
-- users every right on each new table, sequence and function in the public
-- schema, and every role could run each new function. A new table also starts
-- with row-level security off. Every migration so far took those rights back
-- by hand; one forgotten line would have left a table open to anyone.
--
-- From now on, objects that migrations create (as the postgres role) start
-- with no rights for these roles. Each migration grants exactly what it needs,
-- as they already do. Nothing that exists today changes. The service role
-- (Edge Functions) keeps its defaults. supabase/tests/rights_matrix.test.sql
-- checks both the defaults and every right that exists.

alter default privileges for role postgres in schema public
  revoke all on tables from anon, authenticated;
alter default privileges for role postgres in schema public
  revoke all on sequences from anon, authenticated;
alter default privileges for role postgres in schema public
  revoke execute on functions from anon, authenticated;
-- Functions are runnable by every role unless taken back, in any schema.
alter default privileges for role postgres
  revoke execute on functions from public;
