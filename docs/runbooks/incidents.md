# Runbook: when something goes wrong

What to do first, by problem. "Owner" here means the platform owner, the only
person with access to Supabase, Stripe and GitHub settings.

## Always

1. **Write down** the time, who noticed, and what they saw, in the private log
   outside this repository.
2. **Stop the harm first,** find the cause second.
3. **Change nothing in the database by hand** except the steps written here.
4. **Never paste** keys, codes, names or emails into chat, GitHub or an email.
5. **Afterwards,** write what happened, why, and what will stop it next time.

## Members cannot check in

Find out how many gyms are affected.

- **One gym.** Check the desk phone's internet. Without it the desk still
  works: codes are saved and sent later. On the dashboard, check that the
  business is active, the branch is approved and the person is on its desk list.
- **One member.** Ask them to open **My membership** in the app. No code is
  given without a paid period, after the last visit of a limited plan, or until
  they agree to the current terms.
- **Every gym.** Check [Supabase's status page](https://status.supabase.com),
  then the project's own health in the Supabase dashboard. The member's phone
  needs the server to get a code, so nobody can enter until it is back. Tell the
  gyms, and let each gym decide about regulars at the door. A visit without a
  code is not recorded and not paid.

## A payment went through but there is no membership

1. In Stripe, open the webhook's list of messages. A failed one shows here.
2. If messages fail, the owner reads the `stripe-webhook` log in Supabase. It
   gives a short reason:

   | Reason | Meaning |
   |---|---|
   | `unknown_price` | The plan has no matching Stripe price. The owner runs `supabase/seed/set-stripe-price.sql` |
   | `unknown_customer` | The payer has no account here, for example it was erased. Look into it: money was taken |
   | `unexpected_currency` | A price that is not in AED |

3. Fix the cause, then use **Resend** in Stripe. Sending a message twice is
   safe: the same invoice is only counted once.

Never add a membership period by hand. It would change what gyms are paid.

## Stop new payments

If people are charged wrongly, the owner takes the plan off sale. Members who
already pay keep their membership, and the app says it is not on sale yet.

```sql
update public.plans set is_active = false;
```

Set the right plan back to `true` when it is fixed. This does not stop renewals:
those are paused or cancelled in Stripe.

## A lost phone or a stolen account

| Whose | Do this now |
|---|---|
| Front desk | **Remove** them from the branch on the dashboard. It works at once |
| Gym owner | **Remove** them as owner on the dashboard. It works at once |
| Administrator | The owner runs the statement below. It works at once |
| Member | They use **Forgot password** in the app, which signs out every other device |
| Platform owner | Change the passwords of Supabase, GitHub, Stripe and email, sign out all sessions there, then replace the keys (next section) |

```sql
delete from public.admins where id = (select id from auth.users where email = 'person@example.test');
```

Then look at what the account did. `actor_id` is the account's id:

```sql
select created_at, action, entity, entity_id
from public.audit_log
where actor_id = 'PASTE-ACCOUNT-ID' and created_at > now() - interval '7 days'
order by created_at desc;
```

Give access back only after speaking to the person, not by email alone. After a
lost phone, two-step sign-in is reset with `supabase/seed/reset-two-step.sql`.

## A key got out

A key is out if it was in chat, in a screenshot, in the repository or on a lost
computer. Deleting the message is not enough: **replace the key.** Only the
owner does this.

1. Make a new key in Stripe or Supabase and save it in the secret manager.
2. Check that the platform works with the new key.
3. Turn the old key off, and check that it no longer works.
4. Look in that service's log for use you do not recognise.

The browser key (`sb_publishable_…`) is public by design and is not an incident.
The rules in the database protect the data, not that key.

## Someone may have seen personal data

1. Close the way in: remove the account, replace the key, or pause the project.
2. **Do not delete anything.** Logs show what was seen.
3. Write down which data, how many people, and from when to when.
4. **Call counsel the same day.** The law may set a deadline for telling the
   data office and the people affected. **Unconfirmed:** the deadline and the
   wording need counsel, before launch.
5. Tell members or gyms only with wording counsel has agreed.

## Bad data, or a change that broke something

1. Stop using the broken part. Suspend a gym or take a plan off sale if needed.
2. A bad app or dashboard version is replaced by a new one. A bad database
   change is fixed by a new migration, never by editing the old one.
3. Restoring a backup is the last step. It loses everything since the backup,
   visits and payments included, and brings back accounts erased since then,
   which must be erased again. **Unconfirmed:** how often this project is backed
   up depends on the Supabase plan. Check it before launch and try one restore.

## Monthly check

Five minutes, on the 1st. The owner runs:

```sql
-- Accounts that should have been deleted by now. Expect 0.
select count(*) as overdue
from public.members
where deleted_at is null and deletion_requested_at < now() - interval '11 days';

-- The nightly and hourly jobs, and how each one last went. Expect 'succeeded'.
select j.jobname, d.status, d.start_time
from cron.job j
left join lateral (
  select r.status, r.start_time from cron.job_run_details r
  where r.jobid = j.jobid order by r.start_time desc limit 1
) d on true;
```

On the dashboard, **Billing** should show nothing stuck, and **Flagged visits**
and **Record reports** should have nothing old waiting.
