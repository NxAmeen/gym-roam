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
  await page.goto('/');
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
