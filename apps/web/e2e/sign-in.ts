import { expect, type Page } from '@playwright/test';

import { totp } from './totp';

/**
 * Signs in and completes a real two-step setup, as a new administrator or gym
 * owner would, then waits for that role's first screen.
 */
export async function signInWithNewAuthenticator(
  page: Page,
  email: string,
  role: 'admin' | 'owner' = 'admin',
) {
  // Opened again if the page did not load: on a CI machine the network can
  // change for a moment, and the browser then drops a file.
  await expect(async () => {
    await page.goto('/');
    await expect(page.getByLabel('Email')).toBeVisible({ timeout: 5000 });
  }).toPass({ timeout: 20_000 });
  await page.getByLabel('Email').fill(email);
  await page.getByLabel('Password').fill(process.env.E2E_PASSWORD!);
  await page.getByRole('button', { name: 'Sign in' }).click();

  await page.getByRole('button', { name: 'Set up authenticator app' }).click();
  // The key shown under "Cannot scan?", read the way a person would type it.
  const key = await page.locator('code').innerText();
  await page.getByLabel('6-digit code').fill(totp(key));
  await page.getByRole('button', { name: 'Confirm code' }).click();

  const home =
    role === 'admin'
      ? page.getByRole('navigation', { name: 'Sections' })
      : page.getByRole('heading', { name: 'Your gym visits' });
  await expect(home).toBeVisible();
}
