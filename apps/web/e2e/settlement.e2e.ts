import { expect, test } from '@playwright/test';

import { accounts, settleGym } from './setup';
import { signInWithNewAuthenticator } from './sign-in';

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
