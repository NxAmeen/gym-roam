# ADR-010: Account deletion

**Status:** Decided by the owner, 2026-12-10. Legal review still needed.

## Decision
- A member asks for deletion in the app and has 10 days to cancel. The account works as normal during that time.
- After 10 days a daily job removes the login and erases name, email and Emirate. An active subscription is ended.
- Visit and subscription records stay, so partner payouts can still be reproduced.
- Workout history is erased. It counts as health data and no payout depends on it.
- The login system's own log keeps its entries, without the member's email or network address.
- If renewal at Stripe is still on at that point, the server cancels it at once, with no refund. The Stripe reference waits on a private list, with no member id, until Stripe confirms. The app also tries to stop renewal when the member asks, but the server does not depend on it. See the payouts runbook, section 7.
- The audit log never keeps Stripe customer, subscription or invoice ids, so they cannot outlive the account there. Changes to billing and membership periods are still logged without them.

## Why
Deleting everything would make past partner payments impossible to check.

## Consequences
- The remaining records still share a random member id. Someone with database access could group one unnamed person's visits.
- `members` rows no longer disappear when a login is removed. A trigger erases their details instead.
- The job runs at 22:15 UTC, so deletion happens up to a day after day 10. Each account is deleted on its own: one with a problem is tried again the next night and does not hold up the others.
- Consent version and time stay on the erased row.

## Open, for legal counsel
- Whether keeping records this way meets UAE data protection rules.
- How long backups may keep erased data.
- Refunds for a subscription ended by deletion.
