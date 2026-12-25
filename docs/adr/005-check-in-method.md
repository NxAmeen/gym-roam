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

## Offline check-in (added 2026-12-10)

- Only the gym desk may be offline. The member's phone still needs a
  connection to get a code.
- Without a connection the desk saves the code, the time it saw it and a
  save id, and staff let the member in. Staff do not see the member's name.
- When the connection is back, the desk sends each save. The server checks the
  code as it was when the desk saw it: unused, within its 60 seconds, not the
  staff member's own, and a membership active at that time.
- The app sends saved visits by itself when it opens or comes back to the
  front, and the home screen warns while any are unsent (added 2026-12-25).
- Only the gap between the seen time and the sent time is used, so a wrong
  phone clock does not matter.
- Valid saves become normal visits at the seen time. Failed saves go to
  `offline_rejections` for administrators, with no member or code, and are
  never counted. Who pays for them is decided with payouts (ADR-006).
- Saves older than 24 hours are flagged. Ten wrong saved codes in an hour
  block that staff account for a while. Sending the same save again gives the
  first answer.
- Every check-in attempt has an id, online ones too (added 2026-12-12). If an
  online check-in succeeds but the reply is lost, the desk saves the attempt
  with the same id. It is counted once and not flagged. A copied code is a new
  attempt and is still flagged.

## How long codes are kept (added 2026-12-25)

- A nightly job clears codes two days after they end, and wrong-code attempts
  after one day. The visit stays, and its unique token id still stops a second
  visit from the same code.

## Not decided or not built

- Member's phone without a connection: not built.
- Visit limits and repeat visits on the same day. These affect payouts and
  belong with ADR-006.
- Plans, prices, payments and grace periods.
- Account deletion: members with visits or subscriptions cannot be deleted
  until an anonymisation flow exists.
