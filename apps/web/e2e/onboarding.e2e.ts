import { expect, test } from '@playwright/test';

import { accounts } from './setup';
import { signInWithNewAuthenticator } from './sign-in';

const business = 'E2E Fitness LLC';
const branch = 'E2E Marina Branch';

test('an administrator onboards a gym business', async ({ page }) => {
  await signInWithNewAuthenticator(page, accounts.onboardingAdmin);

  await page.getByLabel('Business name').fill(business);
  await page.getByRole('button', { name: 'Add business' }).click();
  const gym = page.getByRole('region', { name: business });
  await expect(gym).toBeVisible();

  await gym.getByLabel('Trade licence number').fill('CN-E2E-0001');
  await gym.getByLabel('Contact name').fill('Test Contact');
  await gym.getByLabel('Contact email').fill('contact@example.test');
  await gym.getByLabel('Contact phone').fill('+971 50 000 0000');
  await gym.getByRole('button', { name: 'Save details' }).click();

  await gym.getByLabel('Branch name').fill(branch);
  await gym.getByLabel('Emirate').selectOption('Dubai');
  await gym.getByLabel('Address').fill('1 Test Street');
  await gym.getByRole('button', { name: 'Add branch' }).click();
  await gym.getByRole('button', { name: `Approve ${branch}` }).click();
  await expect(gym.getByRole('button', { name: `Suspend ${branch}` })).toBeVisible();

  await gym.getByLabel('Owner email').fill(accounts.owner);
  await gym.getByRole('button', { name: 'Add owner' }).click();
  await expect(gym.getByText(accounts.owner)).toBeVisible();

  // After a reload, everything comes back from the database.
  await page.reload();
  const saved = page.getByRole('region', { name: business });
  await expect(saved.getByLabel('Trade licence number')).toHaveValue('CN-E2E-0001');
  await expect(saved.getByLabel('Contact email')).toHaveValue('contact@example.test');
  await expect(saved.getByRole('button', { name: `Suspend ${branch}` })).toBeVisible();
  await expect(saved.getByText('Dubai, 1 Test Street')).toBeVisible();
  await expect(saved.getByText(accounts.owner)).toBeVisible();
});
