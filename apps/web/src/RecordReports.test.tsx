import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, RecordReport } from './api';
import { App } from './App';

afterEach(cleanup);

const visitReport: RecordReport = {
  id: 'r1',
  kind: 'visit',
  status: 'open',
  note: 'I was not there that day.',
  reply: null,
  createdAt: '2026-12-17T08:00:00+00:00',
  resolvedAt: null,
  memberEmail: 'member@example.test',
  gymName: 'Marina Branch',
  emirate: 'Dubai',
  // 20:30 UTC is just after midnight the next day in the UAE.
  checkedInAt: '2026-12-10T20:30:00+00:00',
  planName: null,
  periodStart: null,
  periodEnd: null,
};

const membershipReport: RecordReport = {
  ...visitReport,
  id: 'r2',
  kind: 'membership',
  status: 'fixed',
  note: 'The price is wrong.',
  reply: 'We corrected it.',
  resolvedAt: '2026-12-18T08:00:00+00:00',
  gymName: null,
  emirate: null,
  checkedInAt: null,
  planName: 'Monthly',
  periodStart: '2026-11-30T20:00:00+00:00',
  periodEnd: '2026-12-31T20:00:00+00:00',
};

// Only what the admin pages use.
function fakeApi(overrides: Partial<AdminApi> = {}): AdminApi {
  return {
    hasSession: vi.fn(async () => true),
    onSignedOut: vi.fn(() => () => {}),
    secondStep: vi.fn(async () => ({ needed: 'none' as const })),
    isAdmin: vi.fn(async () => true),
    listPartners: vi.fn(async () => []),
    listLocations: vi.fn(async () => []),
    listOwners: vi.fn(async () => []),
    listStaff: vi.fn(async () => []),
    listFlaggedVisits: vi.fn(async () => []),
    listBillingStops: vi.fn(async () => []),
    listRecordReports: vi.fn(async () => [visitReport, membershipReport]),
    resolveRecordReport: vi.fn(async () => {}),
    ...overrides,
  } as unknown as AdminApi;
}

async function openReports(api: AdminApi) {
  render(<App api={api} />);
  fireEvent.click(await screen.findByRole('button', { name: 'Record reports' }));
}

const openRow = async () =>
  within((await screen.findByText('I was not there that day.')).closest('li')!);

describe('record reports', () => {
  it('counts open reports in the menu', async () => {
    render(<App api={fakeApi()} />);

    expect(
      await screen.findByRole('button', { name: 'Record reports', description: '1 waiting' }),
    ).toBeTruthy();
  });

  it('shows who reported which visit, on the UAE clock', async () => {
    await openReports(fakeApi());
    const row = await openRow();

    expect(row.getByText('member@example.test')).toBeTruthy();
    expect(row.getByText('Visit: Marina Branch, Dubai')).toBeTruthy();
    expect(row.getByText('11 Dec 2026, 00:30')).toBeTruthy();
    expect(row.getByText('Waiting for an answer')).toBeTruthy();
  });

  it('shows an answered membership report with its dates and reply', async () => {
    await openReports(fakeApi());
    const row = within((await screen.findByText('The price is wrong.')).closest('li')!);

    expect(row.getByText('Membership: Monthly')).toBeTruthy();
    expect(row.getByText('1 Dec 2026 to 1 Jan 2027')).toBeTruthy();
    expect(row.getByText('Fixed: We corrected it.')).toBeTruthy();
    expect(row.queryByRole('button', { name: 'Send answer' })).toBeNull();
  });

  it('answers a report and reloads the list', async () => {
    const api = fakeApi();
    await openReports(api);
    const row = await openRow();
    const loads = vi.mocked(api.listRecordReports).mock.calls.length;

    fireEvent.click(row.getByLabelText('Not a mistake'));
    fireEvent.change(row.getByLabelText('Reply to the member'), {
      target: { value: '  The desk scanned your code.  ' },
    });
    fireEvent.click(row.getByRole('button', { name: 'Send answer' }));

    await waitFor(() =>
      expect(api.resolveRecordReport).toHaveBeenCalledWith(
        'r1',
        'not_a_mistake',
        'The desk scanned your code.',
      ),
    );
    await waitFor(() =>
      expect(vi.mocked(api.listRecordReports).mock.calls.length).toBeGreaterThan(loads),
    );
  });

  it('updates the menu count after a report is answered and another section is opened', async () => {
    let answered = false;
    const api = fakeApi({
      listRecordReports: vi.fn(async () =>
        answered
          ? [{ ...visitReport, status: 'fixed' as const, reply: 'Done.' }, membershipReport]
          : [visitReport, membershipReport],
      ),
      resolveRecordReport: vi.fn(async () => {
        answered = true;
      }),
    });
    await openReports(api);
    expect(
      await screen.findByRole('button', { name: 'Record reports', description: '1 waiting' }),
    ).toBeTruthy();

    const row = await openRow();
    fireEvent.click(row.getByLabelText('Fixed'));
    fireEvent.change(row.getByLabelText('Reply to the member'), { target: { value: 'Done.' } });
    fireEvent.click(row.getByRole('button', { name: 'Send answer' }));
    await waitFor(() => expect(api.resolveRecordReport).toHaveBeenCalled());

    fireEvent.click(screen.getByRole('button', { name: 'Flagged visits' }));

    await waitFor(() =>
      expect(
        screen.queryByRole('button', { name: 'Record reports', description: '1 waiting' }),
      ).toBeNull(),
    );
  });

  it('needs an outcome and a reply', async () => {
    const api = fakeApi();
    await openReports(api);
    const row = await openRow();

    fireEvent.click(row.getByRole('button', { name: 'Send answer' }));
    expect(await row.findByText('Choose Fixed or Not a mistake, and write a reply.')).toBeTruthy();
    expect(api.resolveRecordReport).not.toHaveBeenCalled();
  });

  it('says when someone already answered it', async () => {
    const api = fakeApi({
      resolveRecordReport: vi.fn(async () => {
        throw { message: 'already_resolved' };
      }),
    });
    await openReports(api);
    const row = await openRow();

    fireEvent.click(row.getByLabelText('Fixed'));
    fireEvent.change(row.getByLabelText('Reply to the member'), { target: { value: 'Done.' } });
    fireEvent.click(row.getByRole('button', { name: 'Send answer' }));

    expect(
      await row.findByText('Someone already answered this report. Reload the page.'),
    ).toBeTruthy();
  });

  it('says when the list cannot load', async () => {
    await openReports(
      fakeApi({
        listRecordReports: vi.fn(async () => {
          throw new Error('offline');
        }),
      }),
    );

    expect((await screen.findByRole('alert')).textContent).toBe('Could not load record reports.');
  });

  it('says when there are none', async () => {
    await openReports(fakeApi({ listRecordReports: vi.fn(async () => []) }));

    expect(await screen.findByText('No reports.')).toBeTruthy();
  });
});
