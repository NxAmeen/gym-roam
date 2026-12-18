import { expect, test } from '@playwright/test';

import { localSql } from './local';
import { accounts, reportNote, reportsBranch } from './setup';
import { signInWithNewAuthenticator } from './sign-in';

test('an administrator answers a member’s report and the visit stays as it was', async ({
  page,
}) => {
  await signInWithNewAuthenticator(page, accounts.reportsAdmin);
  const menu = page.getByRole('navigation', { name: 'Sections' });
  const reports = menu.getByRole('button', { name: 'Record reports' });

  // Setup left one open report, and the menu says so.
  await expect(reports).toHaveAccessibleDescription('1 waiting');
  await reports.click();

  const report = page.getByRole('listitem').filter({ hasText: reportNote });
  await expect(report).toContainText(accounts.member);
  await expect(report).toContainText(`Visit: ${reportsBranch}, Dubai`);
  await expect(report).toContainText('Waiting for an answer');

  await report.getByLabel('Not a mistake').check();
  await report.getByLabel('Reply to the member').fill('The desk scanned your code.');
  await report.getByRole('button', { name: 'Send answer' }).click();
  await expect(report).toContainText('Not a mistake: The desk scanned your code.');
  await expect(report.getByRole('button', { name: 'Send answer' })).toHaveCount(0);

  // The count is read again when another section is opened.
  await menu.getByRole('button', { name: 'Gyms' }).click();
  await expect(reports).not.toHaveAccessibleDescription(/waiting/);

  // The answer is saved, and the visit itself was not touched.
  const [saved] = localSql(
    `select status, reply from public.record_reports where note = '${reportNote}'`,
  );
  expect(saved).toEqual({ status: 'not_a_mistake', reply: 'The desk scanned your code.' });
  const [visits] = localSql(
    `select count(*)::int as n from public.check_ins c
       join public.gym_locations l on l.id = c.gym_location_id
      where l.name = '${reportsBranch}'`,
  );
  expect(visits).toEqual({ n: 1 });
});
