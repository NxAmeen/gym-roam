import { randomBytes } from 'node:crypto';

import { createClient } from '@supabase/supabase-js';

import { localExec, localSql, localStack } from './local';

// Made-up accounts. One administrator per test file, so their one-time codes
// never clash. Passwords are new each run, kept in memory, never printed.
export const accounts = {
  onboardingAdmin: 'e2e-admin-onboarding@example.test',
  settlementAdmin: 'e2e-admin-settlement@example.test',
  owner: 'e2e-owner@example.test',
  member: 'e2e-member@example.test',
};

// The gym the settlement test pays: one 300 AED period last month, 3 visits.
export const settleGym = 'E2E Settle Gym';

function lastMonth(): { year: number; month: number } {
  const [year, month] = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Dubai' })
    .format(new Date())
    .split('-')
    .map(Number);
  return month === 1 ? { year: year - 1, month: 12 } : { year, month: month - 1 };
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

  const { year, month } = lastMonth();
  const day = (d: number) =>
    `'${year}-${String(month).padStart(2, '0')}-${String(d).padStart(2, '0')} 10:00+04'`;

  localExec(`
do $$
declare
  member uuid := (select id from auth.users where email = '${accounts.member}');
  plan uuid;
  partner uuid;
  branch uuid;
begin
  insert into public.admins (id)
  select id from auth.users
  where email in ('${accounts.onboardingAdmin}', '${accounts.settlementAdmin}');

  insert into public.plans (name, price, is_active) values ('E2E Plan', 300, false)
  returning id into plan;
  insert into public.partners (legal_name, status) values ('${settleGym}', 'active')
  returning id into partner;
  insert into public.gym_locations (partner_id, name, emirate, address, status)
  values (partner, 'E2E Settle Branch', 'Dubai', '1 Test Street', 'approved')
  returning id into branch;

  insert into public.subscriptions (member_id, plan_id, amount_aed, status, period_start, period_end)
  values (member, plan, 300, 'lapsed', ${day(1)}, ${day(25)});

  insert into public.check_ins (member_id, gym_location_id, checked_in_at, verification_method, verified_by, token_id)
  select member, branch, at, 'qr', member, gen_random_uuid()
  from unnest(array[${day(3)}, ${day(4)}, ${day(5)}]::timestamptz[]) as at;
end $$;
`);
}
