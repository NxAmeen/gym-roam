# ADR-004: Payment gateway and billing

- Status: Decided by the owner, 2026-12-14
- Related risks: R-02 (payout disputes), R-03 (regulatory review)
- Related: ADR-001 (one platform subscription), ADR-006 (payout model)

## Decision

- **Gateway: Stripe.** Card payments in AED through Stripe's UAE service.
- **Monthly auto-renew.** A member's card is charged each month until they
  cancel.
- **Stripe's hosted pages.** Members pay on Stripe Checkout and manage or
  cancel on Stripe's billing page (Customer Portal). Card details never reach
  the app, the dashboard or our database.

## How it works

1. The member taps Join. An Edge Function creates a Checkout page for the
   active plan and returns its link. The app opens it in the browser.
2. Stripe sends events to a webhook Edge Function. It checks Stripe's
   signature before reading anything, and records each event id once, so a
   repeated event changes nothing. Stripe does not send events in order, so
   for a subscription change it saves Stripe's current copy, not the event's.
3. Each paid monthly invoice adds one membership period to `subscriptions`,
   with the amount paid copied in. Settlements (ADR-006) work on these periods
   unchanged.
4. A failed renewal adds no period, so access ends when the paid period ends.
5. Cancelling stops the next charge. Access runs to the end of the period
   already paid.
6. A member has one Stripe customer and should have one subscription. Joining
   is refused while Stripe is already charging them, and opening a new payment
   page closes any older one. A late message about an old subscription never
   replaces a live one. If a second live one appears anyway, it is kept beside
   the first (`member_billing.extra_subscription_ids`), so both are stopped when
   the member leaves.
7. Refunds and disputes are handled by an administrator in Stripe's dashboard
   for now, following `docs/runbooks/payouts.md`. A refunded period is not
   edited; see the runbook.

## Rules

- Only Stripe ids are stored (customer, subscription, invoice, event). Never
  card numbers, CVVs or bank details.
- The Stripe secret key and webhook signing secret live only in the secret
  manager (local: the functions secrets file, not committed). Never in the
  repository, the apps or chat.
- Each plan names its Stripe price. Changing a price or plan needs the
  owner's approval (CLAUDE.md, Section 10).
- Test mode is used for all building and testing. Live keys are added by the
  owner after the trade licence and bank account are in place.

## Why

- No setup or monthly fee, which suits a small start (under 500 members).
- Built-in monthly billing, card updates and cancellation, so we build less.
- Hosted pages keep card-security rules to a minimum.
- Test mode lets the build continue before the business is licensed.

## Alternatives considered

- **Telr:** lower card fees, but a setup fee, possibly a monthly fee, and
  automatic monthly charging was not confirmed.
- **Network International, Checkout.com:** suited to larger, established
  businesses; quotes only.

## Open questions

- **VAT [TBD]:** the UAE charges 5% VAT. Until an accountant confirms, prices
  are treated as VAT-inclusive.
- **Consumer rules [TBD]:** auto-renewal, cancellation and refund terms need
  counsel's review before launch (R-03).
- **Fees [TBD]:** Stripe UAE fees were taken from public sources and must be
  confirmed in writing when the account is opened.
