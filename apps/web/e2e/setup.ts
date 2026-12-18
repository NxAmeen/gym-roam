import { randomBytes } from 'node:crypto';

import { createClient } from '@supabase/supabase-js';

import { localExec, localSql, localStack } from './local';

// Made-up accounts. One administrator per test file, so their one-time codes
// never clash. Passwords are new each run, kept in memory, never printed.
export const accounts = {
  onboardingAdmin: 'e2e-admin-onboarding@example.test',
  settlementAdmin: 'e2e-admin-settlement@example.test',
  owner: 'e2e-owner@example.test',
  settleOwner: 'e2e-owner-settle@example.test',
  reportsAdmin: 'e2e-admin-reports@example.test',
  member: 'e2e-member@example.test',
};

// The gym the settlement test pays: one 300 AED period two months back, 3 visits.
// Its owner then checks the statement.
export const settleGym = 'E2E Settle Gym';
export const settleBranch = 'E2E Settle Branch';

// The gym and open report the reports test answers: one visit by the member,
// which the member says was not theirs.
export const reportsBranch = 'E2E Reports Branch';
export const reportNote = 'E2E: I was not at this gym that day.';

// The settlement tests pay a month two months back, not last month: a month
// can be calculated only 24 hours after it ends, so last month would not be
// ready on the 1st and 2nd of every month.
function settleMonthParts(): { year: number; month: number } {
  const [year, month] = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Dubai' })
    .format(new Date())
    .split('-')
    .map(Number);
  const months = year * 12 + (month - 1) - 2;
  return { year: Math.floor(months / 12), month: (months % 12) + 1 };
}

/** The month the settlement tests pay, as YYYY-MM (UAE time). */
export const settleMonth = (() => {
  const { year, month } = settleMonthParts();
  return `${year}-${String(month).padStart(2, '0')}`;
})();

/** A day of that month (UAE time), as YYYY-MM-DD. */
export function settleMonthDay(d: number): string {
  return `${settleMonth}-${String(d).padStart(2, '0')}`;
}

export default async function setup() {
  const { url, key } = localStack();

  // An approved month can never be redone, so each run needs a fresh database.
  const [used] = localSql(
    `select count(*)::int as n from auth.users where email like 'e2e-%@example.test'`,
  );
  if (used?.n !== 0) {
    throw new Error('Test accounts already exist. Run `supabase db reset` first.');
  }

  const password = randomBytes(18).toString('base64url');
  process.env.E2E_PASSWORD = password;
  const client = createClient(url, key, { auth: { persistSession: false } });
  for (const email of Object.values(accounts)) {
    const { error } = await client.auth.signUp({ email, password });
    if (error) throw new Error(`Could not create ${email}: ${error.message}`);
  }

  const day = (d: number) => `'${settleMonthDay(d)} 10:00+04'`;

  localExec(`
do $$
declare
  member uuid := (select id from auth.users where email = '${accounts.member}');
  plan uuid;
  partner uuid;
  branch uuid;
  visit uuid;
begin
  insert into public.admins (id)
  select id from auth.users
  where email in ('${accounts.onboardingAdmin}', '${accounts.settlementAdmin}', '${accounts.reportsAdmin}');

  insert into public.plans (name, price, is_active) values ('E2E Plan', 300, false)
  returning id into plan;
  insert into public.partners (legal_name, status) values ('${settleGym}', 'active')
  returning id into partner;
  insert into public.gym_locations (partner_id, name, emirate, address, status)
  values (partner, '${settleBranch}', 'Dubai', '1 Test Street', 'approved')
  returning id into branch;
  insert into public.partner_owners (user_id, partner_id)
  select id, partner from auth.users where email = '${accounts.settleOwner}';

  insert into public.subscriptions (member_id, plan_id, amount_aed, status, period_start, period_end)
  values (member, plan, 300, 'lapsed', ${day(1)}, ${day(25)});

  insert into public.check_ins (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id)
  select member, branch, at, 'qr', member, gen_random_uuid()
  from unnest(array[${day(3)}, ${day(4)}, ${day(5)}]::timestamptz[]) as at;

  -- One visit now, in its own gym, with an open report from the member. It is
  -- this month, so the settlement test (two months back) never counts it.
  insert into public.partners (legal_name, status) values ('E2E Reports Gym', 'active')
  returning id into partner;
  insert into public.gym_locations (partner_id, name, emirate, address, status)
  values (partner, '${reportsBranch}', 'Dubai', '2 Test Street', 'approved')
  returning id into branch;
  insert into public.check_ins (member_id, gym_location_id, verification_method, verified_by, token_id)
  values (member, branch, 'qr', member, gen_random_uuid())
  returning id into visit;
  insert into public.record_reports (member_id, kind, check_in_id, note)
  values (member, 'visit', visit, '${reportNote}');
end $$;
`);
}
