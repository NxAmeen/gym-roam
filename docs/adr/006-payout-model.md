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

## Not decided

- The gyms' share, and whether it differs by plan or Emirate.
- Refunds and part periods (for example a period ended early by deletion).
- Visit limits on plans.
- Payout transfer method and gateway (ADR-004).
- Legal and tax review (for example VAT on payouts).
