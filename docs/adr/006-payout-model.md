# ADR-006: Payout model and cadence

- Status: Decided by the owner, 2026-12-11
- Related risks: R-02 (payout disputes)

## Decision

- **Split per member.** The gyms' share of a member's payment for one
  membership period goes only to the gyms that member visited in that period,
  in proportion to their paid visits.
- **Paid visits.** At most one paid visit per member, per gym location, per
  day. The day is the UAE calendar day (Asia/Dubai).
- **Monthly.** Partners are settled once a month.

## Example

A member pays AED 300 for a month. Say the gyms' share is AED 210 (a sample
number; see "Gyms' share" below). The member makes 6 paid visits at Gym X and
2 at Gym Y.

| Gym | Paid visits | Amount |
|---|---|---|
| Gym X | 6 of 8 | 210 × 6/8 = AED 157.50 |
| Gym Y | 2 of 8 | 210 × 2/8 = AED 52.50 |

## Rules

1. **When a period is shared.** A member's period is shared out after it ends,
   because its visit count is not final before then. Members join on different
   days, so periods do not match calendar months.
2. **Monthly run.** On the first of each month, every member period that ended
   in the previous month is shared out and added to each partner's settlement.
   Running it again from `check_ins` and `subscriptions` gives the same result.
3. **Not paid.** Visits in `offline_rejections`, and any visit without an
   active membership at that time, are never paid.
4. **No visits.** If a member made no paid visits in a period, the platform
   keeps the gyms' share for that period.
5. **Gyms' share.** A setting, not fixed in code. The amount is decided by
   the owner before the first settlement.
6. **Corrections.** A settled period is never edited. A correction is a new
   line in the next settlement, with a reason, written to `audit_log`.
7. **Rounding.** Each gym's amount is rounded down to the fils. Leftover fils
   go to the gym with the most paid visits in that period (earliest first
   visit if tied), so the amounts always add up to the share.
8. **Branches.** Visits are counted per gym location. The money goes to the
   location's partner.

## Why

- A fixed fee per visit can pay out more than a member paid.
- One shared pool lets a few heavy users lower every gym's rate.
- Splitting per member never pays out more than was collected, and one
  member's habits affect only the gyms that member used.
- One visit per day per gym stops repeat scans from earning twice.
- Monthly matches the monthly plan and means fewer transfers and disputes.

## Consequences

- A gym is paid for a visit up to about two months later (end of the member's
  period, then the next monthly run).
- A visit's value differs by member. Settlement statements must show the
  calculation clearly, per member period, without naming the member.
- Account deletion (ADR-010) keeps visit and subscription records, so erased
  members' periods are still settled.

## How it is built (added 2026-12-12)

- Each membership period keeps a copy of its price (`subscriptions.amount_aed`),
  taken from the plan when the period is created. A later price change does
  not change old settlements.
- The gyms' share is one percentage in `payout_settings`, set by an
  administrator. Each run keeps the percentage it used.
- An administrator calculates a month once it is over. The result is a draft
  and can be calculated again. Approving it locks it: the database refuses any
  later change, even from its owner.
- A period belongs to the month its end falls in, UAE time. Its status does
  not matter: lapsed periods were paid too. A period is settled only once.
- Records: `settlement_runs` (the month), `settlement_memberships` (each
  period counted), `settlement_lines` (what a period pays a branch) and
  `settlements` (each gym business's total). Fees are 0 for now.
- Only administrators can read them. Gym owners see their own approved months,
  per branch, through `owner_statements()`.
- `payouts` records each bank transfer: the full amount of one settlement, with
  its date and reference. The monthly steps and disputes are in
  [the payouts runbook](../runbooks/payouts.md).
- Corrections (rule 6) are in `settlement_corrections`: a gym business, the
  approved month that was wrong, an amount typed by an administrator (plus or
  minus) and a reason its owner can read. A correction joins the next month
  calculated. `settlement_correction_lines` records how much each month used.
- A deduction never takes a month below zero. The rest waits for a later month.
  Additions come out of the platform's share, and deductions go back to it.
  Additions are used first, then deductions, each oldest first.
- A correction can be withdrawn until an approved month has used it. If
  corrections change after a draft was calculated, it must be calculated again
  before it can be approved.

Known limits:

- A visit saved offline and sent after its month was approved is not paid.
  Calculate a few days after the month ends.
- If one member had two overlapping periods, a visit would count in both.
  Periods are not expected to overlap.

## Refunds and card disputes

**Set by the owner's instruction, 2026-12-15. Needs counsel.**

- The platform bears them. Gyms keep what they were paid, and no correction is
  added.
- The owner decides each refund. An administrator never refunds alone.
- A refunded period stays in the records and is still counted, so settlements
  stay reproducible.
- A member whose account is erased has their renewal cancelled at Stripe at
  once, with no refund. Their paid period still counts for payouts
  ([ADR-010](010-account-deletion.md)).
- The steps are in [the payouts runbook](../runbooks/payouts.md), sections 6
  and 7. The webhook ignores refund and dispute events, and no tool cancels a
  period.

## Not decided

- The gyms' share, and whether it differs by plan or Emirate.
- Part periods, for example a period ended early. Needs an engineer today.
- Whether the platform bearing every refund fits the gym contracts and the
  law's refund and cancellation rules (counsel list, section 3).
- Visit limits on plans.
- Payout transfer method and gateway (ADR-004).
- Legal and tax review (for example VAT on payouts).
