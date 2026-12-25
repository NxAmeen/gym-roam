import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, FlaggedVisit } from './api';
import { App } from './App';
import { Flagged } from './Flagged';

afterEach(cleanup);

const flagged: FlaggedVisit = {
  id: 'f1',
  partnerName: 'Test Partner',
  gymName: 'Marina Branch',
  staffEmail: 'desk@example.test',
  // 20:30 UTC is just after midnight the next day in the UAE.
  seenAt: '2026-12-10T20:30:00+00:00',
  reason: 'no_active_subscription',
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
    gymShare: vi.fn(async () => null),
    setGymShare: vi.fn(async () => {}),
    settlementRun: vi.fn(async () => null),
    settlementPartners: vi.fn(async () => []),
    calculateSettlement: vi.fn(async () => {}),
    approveSettlement: vi.fn(async () => {}),
    recordPayout: vi.fn(async () => {}),
    cancelPayout: vi.fn(async () => {}),
    ownerCorrections: vi.fn(async () => []),
    listCorrections: vi.fn(async () => []),
    addCorrection: vi.fn(async () => {}),
    withdrawCorrection: vi.fn(async () => {}),
    ownerStatements: vi.fn(async () => []),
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
    listFlaggedVisits: vi.fn(async () => [flagged]),
    listBillingStops: vi.fn(async () => []),
    listPaymentEvents: vi.fn(async () => []),
    listPrograms: vi.fn(async () => []),
    addProgram: vi.fn(async () => {}),
    updateProgram: vi.fn(async () => {}),
    setProgramStatus: vi.fn(async () => {}),
    listRecordReports: vi.fn(async () => []),
    resolveRecordReport: vi.fn(async () => {}),
    ...overrides,
  };
}

async function openFlagged(api: AdminApi) {
  render(<App api={api} />);
  fireEvent.click(await screen.findByRole('button', { name: 'Flagged visits' }));
}

describe('flagged visits', () => {
  it('shows the gym, staff, UAE time and reason', async () => {
    await openFlagged(fakeApi());

    const row = within((await screen.findByText('Marina Branch, Test Partner')).closest('tr')!);
    expect(row.getByText('11 Dec 2026, 00:30')).toBeTruthy();
    expect(row.getByText('desk@example.test')).toBeTruthy();
    expect(row.getByText('No active membership')).toBeTruthy();
  });

  it('explains each reason in plain words', async () => {
    const reasons = {
      invalid_code: 'Code not recognised',
      expired: 'Code had expired',
      already_used: 'Code already used',
      too_old: 'Sent more than 24 hours late',
      own_code: "Staff member's own code",
      location_unavailable: 'Gym could not admit members',
      staff_removed: 'Staff member removed',
      visit_limit_reached: 'Visit limit reached',
    };
    await openFlagged(
      fakeApi({
        listFlaggedVisits: vi.fn(async () =>
          Object.keys(reasons).map((reason) => ({ ...flagged, id: reason, reason })),
        ),
      }),
    );

    for (const words of Object.values(reasons)) {
      expect(await screen.findByText(words)).toBeTruthy();
    }
  });

  it('copes with a staff account that no longer exists', async () => {
    await openFlagged(
      fakeApi({ listFlaggedVisits: vi.fn(async () => [{ ...flagged, staffEmail: null }]) }),
    );

    expect(await screen.findByText('Account removed')).toBeTruthy();
  });

  it('says when there are none', async () => {
    await openFlagged(fakeApi({ listFlaggedVisits: vi.fn(async () => []) }));

    expect(await screen.findByText('No flagged visits.')).toBeTruthy();
  });

  it('says when they cannot be loaded, without details', async () => {
    await openFlagged(
      fakeApi({
        listFlaggedVisits: vi.fn(async () => {
          throw new Error('permission denied for table offline_rejections');
        }),
      }),
    );

    expect(await screen.findByRole('alert')).toBeTruthy();
    expect(screen.getByRole('alert').textContent).toBe('Could not load flagged visits.');
  });

  it('is not offered to gym owners', async () => {
    const api = fakeApi({ isAdmin: vi.fn(async () => false), isOwner: vi.fn(async () => true) });
    render(<App api={api} />);

    await screen.findByRole('heading', { name: 'Your gym visits' });
    expect(screen.queryByRole('button', { name: 'Flagged visits' })).toBeNull();
    expect(api.listFlaggedVisits).not.toHaveBeenCalled();
  });

  it('can try a failed load again', async () => {
    let up = false;
    const api = {
      listFlaggedVisits: vi.fn(async () => {
        if (!up) throw new Error('down');
        return [];
      }),
    } as unknown as AdminApi;
    render(<Flagged api={api} />);
    await screen.findByText('Could not load flagged visits.');

    up = true;
    fireEvent.click(screen.getByRole('button', { name: 'Try again' }));

    await screen.findByText('No flagged visits.');
  });
});
