# Questions for legal counsel and the accountant

Open questions that need a professional answer before Gym Roam launches to the
public. Nothing here is a legal conclusion. Every item is **unconfirmed**.

Each question gives **what we do now**, with the file that records it, and
**what the answer would change**. If a statement under "what we do now" looks
wrong, tell us: the file named is the source.

## The platform in brief

- **What it is.** Gym Roam is a UAE membership platform. A member pays one
  monthly subscription and can check in at any partner gym in any Emirate.
  Gyms join as partners. The working name may change.
- **Who uses it.** Members (the public), gym staff and owners, and our own
  administrators.
- **Money.** Members pay us through Stripe, on Stripe's own pages, in AED and
  renewing monthly. We never hold card details. Each month we pay gyms a share
  of the subscription money, split by each member's visits
  ([ADR-006](adr/006-payout-model.md)). Transfers to gyms are made at the bank.
- **Data.** Member profile, membership periods, gym visits and workout history,
  held in a managed database service (Supabase). The test project is in Tokyo;
  the final region is not chosen (see 1.1).
- **Status.** In build. No real member data exists. Payments run in Stripe's
  test mode only. The business is not yet licensed and has no bank account.

## 1. Data and privacy

The law we know applies is the Personal Data Protection Law (Federal Decree-Law
No. 45 of 2021). We have not confirmed which of its rules bind us.

**1.1 Must member data stay in the UAE?**
- *Now:* the database service offers no UAE region. The only hosted project,
  `gymroam-uae`, was created in Tokyo (checked on 2026-12-18). It holds no real
  member data. Mumbai is the closest region to the UAE, and we would move to it
  if counsel allows data outside the UAE. Moving means a new project and
  running the migrations again.
- *Answer changes:* the hosting region, and possibly the hosting provider.
  This must be settled before any real member data is stored.

**1.2 Does our deletion model meet the law?**
- *Now:* a member asks for deletion and has 10 days to cancel. After that the
  login is removed and name, email and Emirate are erased. Visit and
  subscription records stay under a random member id, so gym payouts can still
  be checked. Workout history is erased.
  ([ADR-010](adr/010-account-deletion.md))
- *Answer changes:* what we keep, for how long, and whether the random id is
  enough to count as anonymous.

**1.3 How long may backups keep erased data?**
- *Now:* not decided. The database service keeps its own backups.
- *Answer changes:* the backup period we choose, or how we handle restores.

**1.4 What consent do we need, and what must the wording say?**
- *Now:* at sign-up the member agrees to a consent text. We store its version
  and the time, only if it is the current wording. Without current consent a
  member gets no check-in code, no workouts and cannot join until they agree
  in the app; their data copy, reports and deletion never depend on it. When
  the wording changes, every member is asked again. Members can view and copy
  their own data in the app.
- *Answer changes:* the consent wording, and whether separate consents are
  needed (for example for health data in section 2).

**1.5 Gym licence and contact details.**
- *Now:* a partner's trade licence number and contact details are stored. Only
  administrators can read them.
- *Answer changes:* how we must protect and retain them.

**1.6 Stripe keeps an erased person's name and email.**
- *Now:* when an account is erased we cancel its renewal at Stripe and delete
  our copy of the Stripe ids. We do not delete the person's record at Stripe,
  because its invoices are payment and tax records. Stripe still holds the name
  and email used to pay.
  ([ADR-010](adr/010-account-deletion.md), [payouts runbook](runbooks/payouts.md))
- *Answer changes:* whether we must also ask Stripe to delete the customer, and
  what Stripe may keep.

**1.7 Is our correction route enough, and how long may reports be kept?**
- *Now:* members correct their name, Emirate and email in the app. For a visit
  or membership they think is wrong, they send a short report; an
  administrator answers it, and the record itself is not changed (a payout
  mistake is fixed by a correction in a later month). Reports, answered or
  not, are kept until the account is erased, then deleted.
- *Answer changes:* whether members must be able to have visit or membership
  records changed, how fast we must answer, and how long reports may be kept.

## 2. Health data

**2.1 How must workout history be handled, and what consent does it need?**
- *Now:* a member's workout logs (which workout, when, how long) are visible
  only to that member. They are erased with the account. We collect no body
  measurements and no heart rate. If we ever do, it would be asked again.
- *Answer changes:* the consent wording, retention, and whether we may collect
  more.

**2.2 Safety notice.**
- *Now:* workouts carry a safety notice, and the app gives no medical or injury
  advice. The workouts in the app today are unchecked samples that must be
  replaced before launch.
- *Answer changes:* the notice wording, and any liability terms for members.

## 3. Money and consumer rules

**3.1 Auto-renewal, cancellation and refund terms.**
- *Now:* the subscription renews monthly until the member cancels. Cancelling
  stops the next charge and access runs to the end of the paid period. We have
  no written refund terms.
  ([ADR-004](adr/004-payment-gateway.md))
- *Answer changes:* the terms shown at sign-up and checkout, notice before
  renewal, and any cooling-off period.

**3.2 Is it acceptable that the platform bears every refund?**
- *Now:* if a member is refunded or loses a card dispute, the cost comes out of
  our share. Gyms keep what they were paid. The platform owner decides each
  refund. ([payouts runbook](runbooks/payouts.md), section 6)
- *Answer changes:* the refund rule, and what we write in the gym contracts.

**3.3 Refund when an account is deleted mid-period.**
- *Now:* deletion ends the subscription and turns renewal off. Nothing in the
  system refunds the unused part. ([ADR-010](adr/010-account-deletion.md))
- *Answer changes:* whether a refund is owed and how it is worked out.

## 4. Gyms and payouts

**4.1 Gym contract terms that the platform already assumes.**
- *Now:* gyms are paid monthly from the subscription pool, by each member's
  paid visits, one paid visit per member per gym per day. A gym has 30 days from
  approval to dispute a month, and we reply within 5 working days. Payout is
  planned by the 10th of the following month.
  ([ADR-006](adr/006-payout-model.md), [payouts runbook](runbooks/payouts.md))
- *Answer changes:* the partner agreement, and whether these dates and the
  payout model are lawful and fair as written.

**4.2 What must the partner agreement say about member data?**
- *Now:* gym owners see visit counts and times for their own branches, never
  who the member is. Front-desk staff can verify a member at the desk.
- *Answer changes:* data-sharing and confidentiality terms for gyms and staff.

**4.3 Holding and paying out member money.**
- *Now:* money goes from Stripe to us, and we pay gyms by bank transfer. We do
  not hold gym money for them, and the platform keeps a share.
- *Answer changes:* whether any licence is needed for this flow.

## 5. For the accountant

**5.1 VAT.** The UAE charges 5% VAT.
- *Now:* prices are treated as VAT-inclusive. Stripe's tax amount is recorded
  apart on each paid period, and settlements do not yet account for it.
  ([ADR-004](adr/004-payment-gateway.md))
- *Answer changes:* the displayed prices, invoices, and the gym share
  calculation.

**5.2 VAT on the gym share and on Stripe's fees.** How does VAT apply to what we
pay gyms and to what Stripe charges us?

**5.3 Stripe fees.** Confirm Stripe's UAE fees in writing when the account is
opened. The figures we have come from public sources.

## 6. Later: personal trainers (not built)

A trainer marketplace is a possible second phase and a go or no-go decision is
pending. We ask now so the answer can shape that decision.

**6.1** What UAE licensing, certification and liability rules apply to trainers
and to fitness advice sold through an app?
- *Now:* nothing is built. We would list a trainer only after identity and
  certification checks and our approval.
- *Answer changes:* whether we go ahead at all.

## What we have not written

No law, article number or deadline is quoted beyond the Personal Data
Protection Law above. Where we do not know a rule, the question is left open.
