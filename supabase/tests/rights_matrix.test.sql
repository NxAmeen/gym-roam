-- The rights matrix: exactly who may use every table and function.
--
-- This test is strict on purpose. It fails when a table or function is added,
-- or a right changes, without this list being updated too. That makes every
-- new right a deliberate decision. When it fails after your change: check the
-- new right is meant to exist, then update the matching list below.
--
-- Roles: anon (signed out), authenticated (any signed-in person; row-level
-- security and the functions decide the rest), service_role (Edge Functions).
-- Everything is rolled back.

begin;

select plan(16);

-- 1. Every table holding data has row-level security on.
select is(
  (select string_agg(c.relname, ', ' order by c.relname)
     from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity),
  null,
  'every public table has row-level security on');

-- 2-3. Signed-out users get nothing: no table, column or function.
select is(
  (select string_agg(table_name::text || ':' || privilege_type::text, ', ')
     from information_schema.column_privileges
    where table_schema = 'public' and grantee in ('anon', 'PUBLIC')),
  null,
  'signed-out users have no right on any table or column');
select is(
  (select string_agg(n.nspname || '.' || p.proname, ', ')
     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private') and has_function_privilege('anon', p.oid, 'execute')),
  null,
  'signed-out users can run no function');

-- 4. Table-wide rights for signed-in people. Members read their own row
--    (row-level security limits it to theirs).
select results_eq(
  $$select v from (select (table_name::text || ':' || privilege_type::text) collate "default" as v from information_schema.role_table_grants
     where table_schema = 'public' and grantee = 'authenticated') listed order by v collate "C"$$,
  $$values ('members:SELECT')$$,
  'signed-in people have only these table-wide rights');

-- 5. Column rights for signed-in people. Row-level security limits the rows.
select results_eq(
  $$select v from (select (table_name::text || ':' || privilege_type::text || ':' || string_agg(column_name::text, ',' order by column_name::text collate "C")) collate "default" as v
     from information_schema.column_privileges
    where table_schema = 'public' and grantee = 'authenticated'
    group by table_name::text, privilege_type::text) listed order by v collate "C"$$,
  $$values
    ('check_ins:SELECT:checked_in_at,gym_location_id,id,verification_method'),
    ('gym_locations:SELECT:address,emirate,id,latitude,longitude,name'),
    ('gym_staff:SELECT:gym_location_id,user_id'),
    ('members:SELECT:consent_version,consented_at,created_at,deleted_at,deletion_requested_at,email,emirate_of_residence,full_name,id'),
    ('members:UPDATE:emirate_of_residence,full_name'),
    ('plans:SELECT:billing_interval,currency,id,is_active,name,price,visit_limit'),
    ('program_workouts:SELECT:position,program_id,week,workout_id'),
    ('programs:SELECT:id,level,status,title,weeks'),
    ('subscriptions:SELECT:id,period_end,period_start,plan_id,status'),
    ('workout_exercises:SELECT:name,position,reps,sets,workout_id'),
    ('workout_logs:SELECT:completed_at,duration_min,id,member_id,workout_id'),
    ('workouts:SELECT:category,duration_min,id,level,status,title')$$,
  'signed-in people have only these column rights');

-- 6. Functions only the server may run (Stripe webhook, stop list, sign-up).
select results_eq(
  $$select v from (select p.proname::text collate "default" as v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and not has_function_privilege('authenticated', p.oid, 'execute')) listed order by v collate "C"$$,
  $$values ('billing_claim_event'), ('billing_customer'), ('billing_link'), ('billing_mark_stop'),
           ('billing_next_stops'), ('billing_record_paid_period'), ('billing_set_status'),
           ('handle_new_user')$$,
  'only these public functions are closed to signed-in people');

-- 7. Functions signed-in people may call. Each checks the caller itself:
--    admin_* and owner_* their role (tests 9-10), the rest their own data.
select results_eq(
  $$select v from (select p.proname::text collate "default" as v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and has_function_privilege('authenticated', p.oid, 'execute')
    ) listed order by v collate "C"$$,
  $$values
    ('admin_add_correction'), ('admin_add_location'), ('admin_add_owner'), ('admin_add_partner'),
    ('admin_add_program'), ('admin_add_staff'), ('admin_add_workout'), ('admin_approve_settlement'),
    ('admin_calculate_settlement'), ('admin_cancel_payout'), ('admin_gym_share'), ('admin_list_billing_stops'),
    ('admin_list_corrections'), ('admin_list_locations'), ('admin_list_offline_rejections'),
    ('admin_list_owners'), ('admin_list_partners'), ('admin_list_payment_events'), ('admin_list_programs'),
    ('admin_list_record_reports'), ('admin_list_staff'), ('admin_list_workouts'), ('admin_record_payout'),
    ('admin_remove_owner'), ('admin_remove_staff'), ('admin_resolve_record_report'),
    ('admin_save_partner_details'), ('admin_set_gym_share'), ('admin_set_location_status'),
    ('admin_set_partner_status'), ('admin_set_program_status'), ('admin_set_workout_status'),
    ('admin_settlement_partners'), ('admin_settlement_run'), ('admin_update_program'), ('admin_update_workout'),
    ('admin_withdraw_correction'), ('am_i_admin'), ('am_i_owner'), ('cancel_account_deletion'),
    ('consent_status'), ('give_consent'), ('i_have_membership'), ('issue_access_token'), ('log_workout'), ('my_billing'), ('my_data'),
    ('my_membership'), ('my_program'), ('my_progress'), ('my_reports'), ('my_workout_history'),
    ('owner_corrections'), ('owner_list_locations'), ('owner_statements'), ('owner_visit_counts'),
    ('owner_visit_times'), ('program_is_ready'), ('redeem_access_token'), ('redeem_offline_code'),
    ('report_record'), ('request_account_deletion'), ('start_program'), ('stop_program')$$,
  'signed-in people may call exactly these public functions');

-- 8. Private helpers stay private, except the one row-level security uses.
select results_eq(
  $$select v from (select p.proname::text collate "default" as v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'private' and has_function_privilege('authenticated', p.oid, 'execute')
    ) listed order by v collate "C"$$,
  $$values ('is_partner_active')$$,
  'signed-in people may call only this private helper');

-- 9-10. Every administrator or owner function checks the role itself.
select is(
  (select string_agg(p.proname, ', ') from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname like 'admin\_%' and p.prosrc not like '%private.require_admin()%'),
  null,
  'every admin_ function checks for an administrator with two-step sign-in');
select is(
  (select string_agg(p.proname, ', ') from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname like 'owner\_%' and p.prosrc not like '%private.require_owner()%'),
  null,
  'every owner_ function checks for a gym owner with two-step sign-in');

-- 11. Every function that runs with its owner's rights fixes its search path.
select is(
  (select string_agg(n.nspname || '.' || p.proname, ', ')
     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private') and p.prosecdef
      and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')),
  null,
  'every security definer function sets its search path');

-- 12-13. Nothing is broadcast live, and no files are stored.
select is((select count(*)::int from pg_publication_tables where schemaname = 'public'), 0,
  'no public table is in a live (realtime) publication');
select is((select count(*)::int from storage.buckets), 0, 'no storage buckets exist');

-- 14-16. A table, function or sequence created from now on starts closed.
-- Migrations grant what is needed; nothing is open by default.
create table public.rights_matrix_probe (id integer);
create function public.rights_matrix_probe_fn() returns integer language sql as 'select 1';
create sequence public.rights_matrix_probe_seq;

select ok(
  not has_table_privilege('anon', 'public.rights_matrix_probe', 'select,insert,update,delete')
  and not has_table_privilege('authenticated', 'public.rights_matrix_probe', 'select,insert,update,delete'),
  'a new table gives signed-out and signed-in people no rights');
select ok(
  not has_function_privilege('anon', 'public.rights_matrix_probe_fn()', 'execute')
  and not has_function_privilege('authenticated', 'public.rights_matrix_probe_fn()', 'execute'),
  'a new function cannot be run by signed-out or signed-in people');
select ok(
  not has_sequence_privilege('anon', 'public.rights_matrix_probe_seq', 'usage,select,update')
  and not has_sequence_privilege('authenticated', 'public.rights_matrix_probe_seq', 'usage,select,update'),
  'a new sequence gives signed-out and signed-in people no rights');

select * from finish();

rollback;
