import { expect, test } from '@playwright/test';

import { accounts, lastMonthDay, settleBranch, settleGym } from './setup';
import { signInWithNewAuthenticator } from './sign-in';

// The owner test needs the month the administrator test approves.
test.describe.configure({ mode: 'serial' });

test('an administrator settles last month and records the payout', async ({ page }) => {
  await signInWithNewAuthenticator(page, accounts.settlementAdmin);
  await page.getByRole('navigation', { name: 'Sections' }).getByRole('button', { name: 'Settlements' }).click();

  await page.getByLabel('Gyms’ share (%)').fill('70');
  await page.getByRole('button', { name: 'Save share' }).click();

  // The month starts on last month, which setup filled with one 300 AED period.
  await page.getByRole('button', { name: 'Calculate', exact: true }).click();
  await expect(page.getByText('Draft, calculated at 70% to gyms.')).toBeVisible();
  await expect(page.getByText('Collected: AED 300.00')).toBeVisible();
  await expect(page.getByText('To gyms: AED 210.00')).toBeVisible();
  const row = page.getByRole('row', { name: new RegExp(settleGym) });
  await expect(row).toContainText('3');
  await expect(row).toContainText('AED 210.00');

  await page.getByRole('button', { name: 'Approve' }).click();
  await page.getByRole('button', { name: 'Yes, lock this month' }).click();
  await expect(page.getByText('Approved and locked, calculated at 70% to gyms.')).toBeVisible();

  await row.getByLabel(`Bank reference for ${settleGym}`).fill('E2E-REF-0001');
  await row.getByRole('button', { name: `Record payout to ${settleGym}` }).click();
  await expect(row).toContainText('reference E2E-REF-0001');
  await expect(row.getByRole('button', { name: `Cancel payout to ${settleGym}` })).toBeVisible();

  // Still there after a reload.
  await page.reload();
  await page.getByRole('navigation', { name: 'Sections' }).getByRole('button', { name: 'Settlements' }).click();
  await expect(page.getByRole('row', { name: new RegExp(settleGym) })).toContainText(
    'reference E2E-REF-0001',
  );
});

test('the gym owner sees the approved month and the visits', async ({ page }) => {
  await signInWithNewAuthenticator(page, accounts.settleOwner, 'owner');

  const month = new Intl.DateTimeFormat('en-GB', {
    month: 'long',
    year: 'numeric',
    timeZone: 'UTC',
  }).format(new Date(lastMonthDay(1)));
  const statements = page.getByRole('region', { name: 'Monthly statements' });
  const statement = statements.getByRole('table', { name: month });
  await expect(statement.getByRole('row', { name: new RegExp(settleBranch) })).toContainText(
    /3\s*AED 210\.00/,
  );
  await expect(statements).toContainText('Gyms’ share: 70%');
  await expect(statements).toContainText(/Paid on \d{1,2} \w+ \d{4}, reference E2E-REF-0001/);

  // The visits behind it: days 3 to 5 of last month.
  const visits = page.getByRole('region', { name: 'Visits' });
  await visits.getByLabel('From').fill(lastMonthDay(1));
  await visits.getByLabel('To').fill(lastMonthDay(25));
  await visits.getByRole('button', { name: 'Show visits' }).click();
  await expect(visits).toContainText('Total visits: 3');
  await expect(visits.getByRole('list', { name: 'Visits per branch' })).toContainText(
    `${settleBranch}3 visits`,
  );

  // Owners never see who the member is.
  await expect(page.locator('body')).not.toContainText(accounts.member);
});
