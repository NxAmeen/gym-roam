# Runbook: monthly payouts and disputes

How gyms are paid each month, and what to do when one disagrees. The rules
behind the numbers are in [ADR-006](../adr/006-payout-model.md).

The platform works out what is owed and keeps a record. **It never moves money.**
Transfers are made at the bank.

## Who

| Role | Does |
|---|---|
| Admin 1 | Calculates, checks, pays and records |
| Admin 2 | Reviews and approves. A different person from Admin 1 |
| Database owner | Runs the trace query in a dispute |

The platform does not enforce two people. One admin could do every step, so
keeping to this is up to the team.

## Timetable

Dates are in the month after the one being paid, UAE time.

| By | Step | Who |
|---|---|---|
| 3rd | Calculate | Admin 1 |
| 5th | Check | Admin 1 |
| 7th | Approve | Admin 2 |
| 10th | Pay and record | Admin 1 |

Do not calculate before the 3rd. A gym desk without a connection can send its
visits up to 24 hours late, and a visit that arrives after approval is never paid.
The system enforces a floor: it refuses to calculate a month until 24 hours after
it ends, and shows why. The 3rd stays the date to aim for.

## 1. Calculate

1. Open the dashboard and choose **Settlements**.
2. Check **Gyms' share (%)**. Each month keeps the share it was calculated with.
3. Choose the **Month** and press **Calculate**. The result is a draft.

## 2. Check

- [ ] The share shown is the agreed one.
- [ ] No warning about periods with no price. Those pay gyms nothing. The
      dashboard cannot fix this: ask an engineer, and do not approve until it is fixed.
- [ ] **Collected** matches the subscription income for periods that ended in the month.
      It will be above the cash Stripe actually kept by any refunds (section 6),
      because a refunded period is not edited.
- [ ] **To gyms** and **Kept by the platform** add up to **Collected**.
- [ ] **Flagged visits** has been looked through. Flagged visits are not paid.
      Many from one gym may mean a desk problem.
- [ ] No gym's amount is surprising compared with last month.
- [ ] Every amount under **Corrections** matches a case in the log.

If something was fixed, press **Calculate again**. A draft can be recalculated
as often as needed.

## 3. Approve

Admin 2 repeats the checks, then presses **Approve** and **Yes, lock this month**.

**This cannot be undone.** Nobody can change an approved month, not even the
database owner. Owners can see their statement from this moment.

## 4. Pay and record

Pay only after approval. The platform refuses a payment date before it.

For each gym:

1. Make the transfer at the bank, for exactly the amount under **Owed**.
   Take the account details from your own records. The platform does not hold them.
2. In **Settlements**, enter the date and the **bank reference** of the transfer.
   Never enter an account number.
3. Press **Record payout**. The owner now sees the date and reference.

**Recorded by mistake?** Press **Cancel payout**, give a reason, press
**Confirm cancel**, and record it again. This changes the record only. It does
not bring back money.

**Transfer returned by the bank?** Cancel the payout with that reason, sort out
the details with the gym, pay again and record the new reference.

## 5. Disputes

A gym has **30 days from approval** to dispute a month. Reply within
**5 working days**.

1. **Ask for** the month, the branch, what they expected, and the dates they
   think are missing. Note the case in a private log outside this repository.
2. **Check the common causes:**

   | What the gym says | Usual reason |
   |---|---|
   | "We had more visits than that" | Several visits by one member on one UAE day count once |
   | "Visits this month are missing" | A month covers membership periods that *ended* in it. The rest come in a later month |
   | "Visits are missing completely" | They were flagged and never counted. See **Flagged visits** |
   | "Our amount fell, but visits did not" | Members also visited other gyms, so each visit is worth less |

3. **Still unclear?** Trace the amount with the query below.
4. **Reply in writing** with the paid days and how they are counted. Do not send
   `period_ref`, prices, or anything about a member or another gym.
5. **Close the case** in the log with the result.

### If the gym is right

The approved month stays as it is. Fix it with a **correction**, which joins the
next month you calculate.

1. In **Settlements**, go to **Corrections**.
2. Choose the **Gym business**, the **Month that was wrong**, and the **Amount in
   AED**. Use a minus sign to take money back.
3. Write the **Reason**. The gym's owner reads it, so never name a member.
4. Press **Add correction**. Note it in the case log.
5. Admin 2 checks it when approving the next month, under **Corrections**.

- A deduction never takes a month below zero. The rest waits for a later month.
- If a month was already calculated, press **Calculate again** before approving.
- **Entered wrongly?** Press **Withdraw** and give a reason. Once an approved
  month has used it, add a second correction in the other direction instead.
- To pay sooner than the next month, you need a decision from the platform owner.
  Never add the amount to another month's transfer.

### Trace query

Read-only. Shows how one branch's amount was made up, one row per membership
period, without names or emails. Change the month, business and branch.

```sql
begin read only;
select l.membership_id                                  as period_ref,
       (s.period_start at time zone 'Asia/Dubai')::date as period_start,
       (s.period_end at time zone 'Asia/Dubai')::date   as period_end,
       m.gym_share,
       m.paid_visits                                    as visits_at_all_gyms,
       l.paid_visits                                    as visits_at_this_branch,
       l.amount,
       (select array_agg(distinct (c.checked_in_at at time zone 'Asia/Dubai')::date)
          from check_ins c
          where c.member_id = s.member_id
            and c.gym_location_id = l.gym_location_id
            and c.checked_in_at >= s.period_start
            and c.checked_in_at < s.period_end)         as paid_days
from settlement_lines l
join settlement_runs r        on r.id = l.run_id
join settlement_memberships m on m.id = l.membership_id
join subscriptions s          on s.id = m.subscription_id
join gym_locations g          on g.id = l.gym_location_id
join partners p               on p.id = l.partner_id
where r.month = '2026-11-01'
  and p.legal_name = 'Business name'
  and g.name = 'Branch name'
order by s.period_end, l.membership_id;
rollback;
```

Each row's amount is `gym_share × visits_at_this_branch ÷ visits_at_all_gyms`,
rounded down to the fils. Leftover fils go to the branch with the most visits.
The rows add up to the branch's amount on the statement.

## 6. Refunds and card disputes

Members pay Stripe, not a gym, so these are handled in Stripe's dashboard
([ADR-004](../adr/004-payment-gateway.md)).

**The platform does not hear about them.** The webhook ignores refunds and
disputes, and there is no tool to cancel a membership period. A refunded
period stays in the records and is still counted in settlements at its full
price. Do not try to change it.

### The rule

**The platform bears a refund.** The refund comes out of the platform's share.
Gyms keep what they were paid, so a gym is never out of pocket because of a
member's refund. Do not add a correction for a refund.

### Refund

An administrator never refunds alone. The platform owner decides each one.
No refund window is written here, because the consumer rules are not yet
reviewed (see below).

1. **Log the case** in the private log outside this repository: the date, the
   member's account id (no name or email), the period, the amount and why.
2. **Ask the platform owner.** Wait for a written yes.
3. **Refund in Stripe's dashboard**, only the amount the owner approved.
4. **Leaving?** If the member is leaving, make sure renewal is off, or they
   will be charged again next month. The member can do this under
   **Manage or cancel** in the app. Otherwise cancel the subscription in Stripe.
5. **Close the case** in the log.

A refund does not end the member's access by itself. Access follows the period
already recorded. Whether it should end early is the owner's decision, and
today it needs an engineer.

### Card dispute (chargeback)

Stripe takes the money back at once and may charge a fee. The platform owner
answers in Stripe, before the deadline Stripe shows on the dispute.

1. **Log the case** as for a refund.
2. **Collect the evidence** for that member only: the dates of their paid
   visits, from the trace query above, and the plan they paid for.
3. **The owner submits it** in Stripe.
4. **Close the case** with the result. A lost dispute is handled like a refund:
   the platform bears it, and no correction is added.

Never send Stripe, or anyone, details of another member or another gym.

## 7. Members who deleted their account

Erasing an account removes our copy of the member's Stripe ids. If renewal was
still on, Stripe would keep charging. So the erase job first saves the Stripe
subscription id on a private list (`billing_stops`, no member id). Every hour,
when something is waiting, the database calls the `stop-erased-billing`
function. It cancels each subscription at Stripe at once, with no refund, and
marks it done. A failed try stays on the list and is tried again an hour later.

If the member was paying twice, both subscriptions are put on the list. After
the erase, Stripe's own "cancelled" message is accepted quietly. A *payment*
from an erased member still shows as failed in Stripe's webhook list: look into
it, because money was taken from someone we can no longer find.

To see whether any current member is paying twice (normally none):

```sql
select count(*) from public.member_billing where cardinality(extra_subscription_ids) > 0;
```

If there is one, tell the platform owner. The owner cancels the extra one in
Stripe and decides on a refund (section 6).

Nothing is needed day to day. Check it on the dashboard under **Billing**: it
lists waiting cancellations, those finished in the last 30 days, and the latest
Stripe events. One waiting more than two hours shows as "Stuck", and the menu
shows how many are stuck beside **Billing**. The page only shows; it changes
nothing. Without the dashboard, the same check in SQL:

```sql
select count(*) filter (where stopped_at is null) as waiting,
       max(attempts) filter (where stopped_at is null) as most_tries,
       min(queued_at) filter (where stopped_at is null) as oldest
from public.billing_stops;
```

- **Waiting for more than two hours** means the hourly call is not working or
  Stripe is failing. Read `last_error` on the waiting rows: it is a short code,
  never personal data. Fix the cause. Do not edit or delete rows.
- **Setup, once per environment (owner only).** Deploy the function with
  `--no-verify-jwt`, because the caller is the database. Set the secret
  `BILLING_STOP_SECRET` for functions. In the database vault, store the
  function's address as `billing_stop_url` and the same secret value as
  `billing_stop_secret`. Until both exist, the hourly call does nothing and
  entries only wait. Never put the values in the repository or in chat.
- If someone cancelled a subscription by hand in Stripe, the next run should
  find it already gone and mark it done. **Unconfirmed:** check this in
  Stripe's test mode.

## Never

- Pay a month before it is approved.
- Try to change an approved month or a recorded payout in the database.
- Enter an account number anywhere in the platform.
- Tell a gym who a member is, what another gym earned, or that a member was refunded.
- Refund, or answer a dispute, without the platform owner's yes.
- Add a correction for a refund or a lost dispute.
- Edit or delete rows on the stop list by hand.

## Not settled yet

- The gyms' share itself.
- Whether the 30 days, the 10th and the reply time match the gym contracts, and
  how tax such as VAT applies. **Unconfirmed: needs counsel.**
- Whether the platform bearing every refund is acceptable to gyms and fits the
  contracts, and what refund, cancellation and auto-renewal terms the law
  requires. **Unconfirmed: needs counsel.**
- Whether Stripe may keep an erased person's name and email. **Unconfirmed:
  needs counsel** (counsel list, question 1.6).
- Stripe's dispute fee and answer deadline. **Unconfirmed:** check them when
  the Stripe account is opened.
- Periods that end early, and cancelling a recorded period by mistake. Both
  need an engineer today.
