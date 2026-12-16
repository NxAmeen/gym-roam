import { expect, type Page } from '@playwright/test';

import { totp } from './totp';

/** Signs in and completes a real two-step setup, as a new administrator would. */
export async function signInWithNewAuthenticator(page: Page, email: string) {
  await page.goto('/');
  await page.getByLabel('Email').fill(email);
  await page.getByLabel('Password').fill(process.env.E2E_PASSWORD!);
  await page.getByRole('button', { name: 'Sign in' }).click();

  await page.getByRole('button', { name: 'Set up authenticator app' }).click();
  // The key shown under "Cannot scan?", read the way a person would type it.
  const key = await page.locator('code').innerText();
  await page.getByLabel('6-digit code').fill(totp(key));
  await page.getByRole('button', { name: 'Confirm code' }).click();

  await expect(page.getByRole('navigation', { name: 'Sections' })).toBeVisible();
}
