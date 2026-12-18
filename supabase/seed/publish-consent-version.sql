-- Makes a new consent wording current. Run by hand by the owner.
--
-- Do this together with releasing the app version that shows the new wording
-- (apps/mobile/lib/auth/consent.dart, with the same version name). From this
-- moment every member must agree again before getting check-in codes or
-- workouts; their data copy, reports, profile and deletion keep working.
-- Members on an older app are told to update it.
--
--   psql -v version=draft-2 -f supabase/seed/publish-consent-version.sql

begin;
update public.consent_versions set is_current = false where is_current;
insert into public.consent_versions (version, is_current) values (:'version', true);
commit;

select version, is_current from public.consent_versions order by published_at;
