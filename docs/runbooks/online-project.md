# Runbook: setting up an online project

How to make a new Supabase project match the one we test on this computer. Use
it for staging and again for production. The owner does or approves every step.

Keys, passwords and real members' details never go into this repository or a
chat. The project reference (`<ref>` below) and the publishable key are not
secret.

Commands are for PowerShell, from the repository root. Set this first in each
new terminal:

```powershell
$env:SUPABASE_EXPERIMENTAL_STACK = "1"
```

## 1. Create the project

- Create it in the Supabase dashboard, in NxAmeen's Org. Save the database
  password in a password manager.
- Region: Mumbai (`ap-south-1`) is the closest to the UAE. Use test data only
  until counsel answers question 1.1 in `docs/counsel-questions.md`.
- The free plan allows two active projects, and pauses one that is hardly used
  for a week. Do not run real members on it.
- Check that the project is **empty**. If it already has tables, stop: it may
  belong to another app.

## 2. Apply the database changes

Be on an up-to-date `main`. Preview first; this changes nothing:

```powershell
npx supabase db push --remote=<ref> --skip-vault --dry-run
```

Check that the target line names the right project, and that the list is what
you expect. For a new project that is every file in `supabase/migrations`. Then
run it for real:

```powershell
npx supabase db push --remote=<ref> --skip-vault
```

Preview again. It should now say the database is up to date. Sample data is not
loaded, and should not be: never add `--include-seed` here.

## 3. Sign-in settings

A new project starts with settings the app does not expect. Four must change:

| Setting | New project | We need | Why |
|---|---|---|---|
| Email code length | 8 | **6** | The app accepts only 6 digits, so a password reset would fail |
| Secure email change | On | **Off** | The app tells members to click one link, sent to the new address |
| Minimum password length | 6 | **8** | Matches the app |
| Confirm email | On | **Off** for testing | Turn it back on once custom email works (section 6) |

Outside the repository, make a folder with a `supabase` folder inside it, and
save this there as `config.jsonc`:

```json
{
  "project_id": "online-settings",
  "auth": {
    "minimum_password_length": 8,
    "email": {
      "enable_confirmations": false,
      "double_confirm_changes": false,
      "otp_length": 6
    }
  }
}
```

Compare, then apply:

```powershell
npx supabase config diff --workdir <that folder> --remote=<ref>
npx supabase config push --workdir <that folder> --remote=<ref>
```

Only settings in the file are changed. The comparison also lists other
differences, marked `remote_only`; those are left alone. Compare once more
afterwards: nothing should be marked `update`.

**Do not push the repository's own `supabase/config.jsonc`.** It holds values
for this computer, such as a `127.0.0.1` site address.

## 4. Check it

In the dashboard's SQL editor. All three scheduled jobs should be listed, and
the second query should return no rows:

```sql
select jobname, schedule from cron.job order by jobname;

select relname from pg_class
where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity;
```

A day later, check that the jobs ran:

```sql
select j.jobname, d.status, count(*), max(d.start_time) as last_run
from cron.job j join cron.job_run_details d using (jobid)
group by 1, 2 order by 1;
```

## 5. Point the app and dashboard at it

Both need the project address, `https://<ref>.supabase.co`, and its publishable
key, from the project's API key settings. Never use the secret or service role
key here.

The app, on an emulator or a phone:

```powershell
cd apps/mobile
flutter run --dart-define=SUPABASE_URL=https://<ref>.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=<publishable key>
```

The dashboard:

```powershell
cd apps/web
$env:VITE_SUPABASE_URL = "https://<ref>.supabase.co"
$env:VITE_SUPABASE_PUBLISHABLE_KEY = "<publishable key>"
npm run dev
```

`npm run build` uses the same two values, and allows the built page to talk to
that project only. For the store version of the app, see `android-release.md`.

The first administrator: create an account in the app, then run
`supabase/seed/make-admin.sql` by hand. That person must set up two-step
sign-in before the dashboard lets them do anything.

## 6. Before real members join

- [ ] Counsel has answered where member data may be stored, and approved the
      consent wording.
- [ ] The project is on a paid plan, and a backup has been restored once as a
      test. Check what the plan includes:
      <https://supabase.com/docs/guides/platform/backups>.
- [ ] Test plans, gyms, accounts and memberships are gone. On `gymroam` the
      test plan, partner and gym have names starting with "TEST".
- [ ] Custom email (SMTP) is set up with our own domain.
- [ ] The password reset email uses `supabase/templates/recovery.html`, with the
      subject "Your password reset code". Until then a reset email may not show
      the code the app asks for.
- [ ] The site address is the real one. A new project uses `localhost`, which is
      where links in emails would lead.
- [ ] "Confirm email" is on again, and sign-up has been tried with it on.
- [ ] The dashboard is hosted with the headers in `apps/web/vercel.json`.
- [ ] Payments work, in this order: functions deployed, their secrets set (names
      in `.env.example`), the Stripe webhook added, and each plan linked to its
      price with `supabase/seed/set-stripe-price.sql`. `stop-erased-billing` and
      `stripe-webhook` are deployed with `--no-verify-jwt`, because their callers
      are not signed-in members. The first also needs two vault entries
      (`payouts.md`, section 7).
- [ ] One full run on a real phone: sign up, join, get a code, check in at a
      desk, reset the password, change the email.
