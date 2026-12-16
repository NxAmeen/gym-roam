import { defineConfig, devices } from '@playwright/test';

import { localStack } from './e2e/local';

// End-to-end tests: the real dashboard against the LOCAL database.
// Needs a fresh local database: run `supabase db reset` first.
const port = 5174;
const stack = localStack();

export default defineConfig({
  testDir: 'e2e',
  testMatch: '*.e2e.ts',
  globalSetup: './e2e/setup.ts',
  // One at a time: the tests share one database.
  workers: 1,
  fullyParallel: false,
  forbidOnly: !!process.env.CI,
  retries: 0,
  reporter: process.env.CI ? [['list'], ['html', { open: 'never' }]] : 'list',
  use: {
    baseURL: `http://localhost:${port}`,
    trace: 'retain-on-failure',
  },
  projects: [{ name: 'chromium', use: { ...devices['Desktop Chrome'] } }],
  webServer: {
    command: `npm run dev -- --port ${port} --strictPort`,
    // The local address and the local browser key. Local only, never printed.
    env: { VITE_SUPABASE_URL: stack.url, VITE_SUPABASE_PUBLISHABLE_KEY: stack.key },
    url: `http://localhost:${port}`,
    reuseExistingServer: false,
  },
});
