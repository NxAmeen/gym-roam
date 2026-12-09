# ADR-005: Check-in method

- Status: Decided by the owner, 2026-12-10
- Related risks: R-01 (weak connectivity), R-05 (shared access codes)

## Decision

Support both a rotating QR code and a short code. Both carry the same
single-use access token.

## How it works

- A member with an active subscription asks for a token. It is 8 characters,
  from an alphabet without 0, O, 1, I or L, and lasts 60 seconds.
- Asking again cancels the earlier token. Only a SHA-256 hash is stored.
- Staff of the gym scan the QR code or type the short code. The server checks
  the staff assignment, the gym, the token and the subscription, then records
  the visit.
- Five wrong codes in a minute block that staff account for a short time.
- Staff see the member's name, to check the person at the desk.
- Staff cannot admit themselves.

## Choices and reasons

- Database functions, not Edge Functions: single use is enforced in one
  transaction, existing CI tests it, and no service key is needed.
- Short code first: it needs no new packages. QR display and scanning follow.

## Not decided or not built

- Offline check-in. Check-in needs a connection for now (R-01 stays open).
- Visit limits and repeat visits on the same day. These affect payouts and
  belong with ADR-006.
- Plans, prices, payments and grace periods.
- Account deletion: members with visits or subscriptions cannot be deleted
  until an anonymisation flow exists.
