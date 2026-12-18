/// The consent wording members agree to, at sign-up and on the consent screen.
///
/// Change the version whenever the wording changes, and publish the same
/// version on the server (supabase/seed/publish-consent-version.sql) when this
/// app is released. Until then the server keeps asking for the old version.
/// DRAFT: no lawyer has approved it, so use test accounts only.
const consentVersion = 'draft-1';
const consentText =
    'DRAFT: I agree to my details being used to run my membership.';
