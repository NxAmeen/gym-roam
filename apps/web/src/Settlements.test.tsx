import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, SettlementRun } from './api';
import { App } from './App';

afterEach(() => {
  cleanup();
  vi.useRealTimers();
});

const draft: SettlementRun = {
  id: 'r1',
  status: 'draft',
  sharePercent: 70,
  periods: 3,
  periodsWithoutPrice: 0,
  periodsWithoutVisits: 1,
  collected: 700,
  gymsTotal: 280,
  platformKept: 420,
  correctionsTotal: 0,
  needsRecalculation: false,
};

function fakeApi(overrides: Partial<AdminApi> = {}): AdminApi {
  return {
    hasSession: vi.fn(async () => true),
    signIn: vi.fn(async () => {}),
    signOut: vi.fn(async () => {}),
    onSignedOut: vi.fn(() => () => {}),
    secondStep: vi.fn(async () => ({ needed: 'none' as const })),
    startSetup: vi.fn(async () => ({ factorId: 'f', qrCode: '', secret: '' })),
    verifyCode: vi.fn(async () => {}),
    isAdmin: vi.fn(async () => true),
    listPartners: vi.fn(async () => []),
    listLocations: vi.fn(async () => []),
    addPartner: vi.fn(async () => {}),
    saveDetails: vi.fn(async () => {}),
    setPartnerStatus: vi.fn(async () => {}),
    addLocation: vi.fn(async () => {}),
    setLocationStatus: vi.fn(async () => {}),
    listWorkouts: vi.fn(async () => []),
    addWorkout: vi.fn(async () => {}),
    updateWorkout: vi.fn(async () => {}),
    setWorkoutStatus: vi.fn(async () => {}),
    isOwner: vi.fn(async () => false),
    ownerLocations: vi.fn(async () => []),
    visitCounts: vi.fn(async () => []),
    visitTimes: vi.fn(async () => []),
    listOwners: vi.fn(async () => []),
    listStaff: vi.fn(async () => []),
    addStaff: vi.fn(async () => {}),
    removeStaff: vi.fn(async () => {}),
    addOwner: vi.fn(async () => {}),
    removeOwner: vi.fn(async () => {}),
    listFlaggedVisits: vi.fn(async () => []),
    listBillingStops: vi.fn(async () => []),
    listPaymentEvents: vi.fn(async () => []),
    listPrograms: vi.fn(async () => []),
    addProgram: vi.fn(async () => {}),
    updateProgram: vi.fn(async () => {}),
    setProgramStatus: vi.fn(async () => {}),
    listRecordReports: vi.fn(async () => []),
    resolveRecordReport: vi.fn(async () => {}),
    gymShare: vi.fn(async () => 70),
    setGymShare: vi.fn(async () => {}),
    settlementRun: vi.fn(async () => draft),
    settlementPartners: vi.fn(async () => [
      { partnerId: 'p1', legalName: 'Partner One', paidVisits: 8, netAmount: 204.17, settlementId: 's-p1', correctionsAmount: 0, payoutId: null, paidOn: null, reference: null },
      { partnerId: 'p2', legalName: 'Partner Two', paidVisits: 3, netAmount: 75.83, settlementId: 's-p2', correctionsAmount: 0, payoutId: null, paidOn: null, reference: null },
    ]),
    calculateSettlement: vi.fn(async () => {}),
    approveSettlement: vi.fn(async () => {}),
    recordPayout: vi.fn(async () => {}),
    cancelPayout: vi.fn(async () => {}),
    ownerCorrections: vi.fn(async () => []),
    listCorrections: vi.fn(async () => []),
    addCorrection: vi.fn(async () => {}),
    withdrawCorrection: vi.fn(async () => {}),
    ownerStatements: vi.fn(async () => []),
    ...overrides,
  };
}

const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }));
const input = (label: string) => screen.getByLabelText(label) as HTMLInputElement;

async function openSettlements(api: AdminApi) {
  render(<App api={api} />);
  fireEvent.click(await screen.findByRole('button', { name: 'Settlements' }));
  await screen.findByLabelText('Month');
}

describe('settlements', () => {
  it('starts on last month, by the UAE clock', async () => {
    // 21:00 UTC on 31 January is already February in the UAE.
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(new Date('2026-01-31T21:00:00Z'));
    const api = fakeApi();
    await openSettlements(api);

    expect(input('Month').value).toBe('2026-01');
    await waitFor(() => expect(api.settlementRun).toHaveBeenCalledWith('2026-01-01'));
  });

  it('shows the totals and what each gym business is owed', async () => {
    await openSettlements(fakeApi());

    await screen.findByText('Draft, calculated at 70% to gyms.');
    for (const [words, amount] of [
      ['Collected', 'AED 700.00'],
      ['To gyms', 'AED 280.00'],
      ['Kept by the platform', 'AED 420.00'],
    ]) {
      // The amount stays left-to-right inside the sentence.
      const value = screen.getByText(amount);
      expect(value.closest('bdi[dir="ltr"]')).toBeTruthy();
      expect(value.closest('p')!.textContent).toBe(`${words}: ${amount}`);
    }
    expect(screen.getByText('Membership periods: 3 (1 with no visits)')).toBeTruthy();
    const row = within((await screen.findByText('Partner One')).closest('tr')!);
    expect(row.getByText('8')).toBeTruthy();
    expect(row.getByText('AED 204.17').closest('bdi[dir="ltr"]')).toBeTruthy();
  });

  it('warns about periods with no recorded price', async () => {
    await openSettlements(
      fakeApi({ settlementRun: vi.fn(async () => ({ ...draft, periodsWithoutPrice: 2 })) }),
    );

    await screen.findByText(/2 periods have no price recorded/);
  });

  it('keeps a share typed before the saved one has loaded', async () => {
    // Found by the end-to-end test: the late load used to wipe what was typed.
    for (const saved of [null, 60]) {
      let finish: (percent: number | null) => void = () => {};
      const api = fakeApi({
        gymShare: vi.fn(() => new Promise<number | null>((resolve) => (finish = resolve))),
      });
      await openSettlements(api);

      fireEvent.change(input('Gyms’ share (%)'), { target: { value: '70' } });
      await act(async () => finish(saved));

      expect(input('Gyms’ share (%)').value).toBe('70');
      cleanup();
    }
  });

  it('shows the saved share when nothing was typed', async () => {
    await openSettlements(fakeApi({ gymShare: vi.fn(async () => 60) }));

    await waitFor(() => expect(input('Gyms’ share (%)').value).toBe('60'));
  });

  it('saves the gyms’ share', async () => {
    const api = fakeApi({ gymShare: vi.fn(async () => null) });
    await openSettlements(api);
    expect(input('Gyms’ share (%)').value).toBe('');

    fireEvent.change(input('Gyms’ share (%)'), { target: { value: '65' } });
    click('Save share');

    await waitFor(() => expect(api.setGymShare).toHaveBeenCalledWith(65));
  });

  it('calculates the chosen month', async () => {
    const api = fakeApi({ settlementRun: vi.fn(async () => null) });
    await openSettlements(api);
    fireEvent.change(input('Month'), { target: { value: '2026-01' } });
    await screen.findByText('Not calculated yet.');

    click('Calculate');

    await waitFor(() => expect(api.calculateSettlement).toHaveBeenCalledWith('2026-01-01'));
  });

  it('approves only after a second confirmation', async () => {
    const api = fakeApi();
    await openSettlements(api);
    await screen.findByText('Partner One');

    click('Approve');
    expect(api.approveSettlement).not.toHaveBeenCalled();
    click('Yes, lock this month');

    await waitFor(() => expect(api.approveSettlement).toHaveBeenCalledWith('r1'));
  });

  it('offers no changes to an approved month', async () => {
    await openSettlements(
      fakeApi({ settlementRun: vi.fn(async () => ({ ...draft, status: 'approved' as const })) }),
    );

    await screen.findByText('Approved and locked, calculated at 70% to gyms.');
    expect(screen.queryByRole('button', { name: 'Calculate' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Approve' })).toBeNull();
  });

  it('explains why a month could not be calculated', async () => {
    const api = fakeApi({
      settlementRun: vi.fn(async () => null),
      calculateSettlement: vi.fn(async () => {
        throw { message: 'month_not_over' };
      }),
    });
    await openSettlements(api);
    await screen.findByText('Not calculated yet.');

    click('Calculate');

    await screen.findByText(
      'A month can be calculated 24 hours after it ends, so late offline visits are included.',
    );
  });

  it('shows a message without the raw error when loading fails', async () => {
    await openSettlements(
      fakeApi({
        settlementRun: vi.fn(async () => {
          throw new Error('permission denied for table settlement_runs');
        }),
      }),
    );

    await screen.findByText('Could not load this month.');
    expect(screen.queryByText(/permission denied/)).toBeNull();
  });
});
