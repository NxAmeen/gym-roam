import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, BillingStop, PaymentEvent } from './api';
import { App } from './App';

afterEach(cleanup);

const minutesAgo = (minutes: number) => new Date(Date.now() - minutes * 60_000).toISOString();

const waiting: BillingStop = {
  subscriptionId: 'sub_waiting',
  queuedAt: minutesAgo(10),
  stoppedAt: null,
  attempts: 0,
  lastError: null,
};

const stopped: BillingStop = {
  subscriptionId: 'sub_stopped',
  // 20:30 UTC is just after midnight the next day in the UAE.
  queuedAt: '2026-12-10T20:05:00+00:00',
  stoppedAt: '2026-12-10T20:30:00+00:00',
  attempts: 1,
  lastError: null,
};

const event: PaymentEvent = {
  id: 'evt_123',
  type: 'invoice.paid',
  receivedAt: '2026-12-10T20:30:00+00:00',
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
    listFlaggedVisits: vi.fn(async () => []),
    listBillingStops: vi.fn(async () => [waiting, stopped]),
    listPaymentEvents: vi.fn(async () => [event]),
    listPrograms: vi.fn(async () => []),
    addProgram: vi.fn(async () => {}),
    updateProgram: vi.fn(async () => {}),
    setProgramStatus: vi.fn(async () => {}),
    listRecordReports: vi.fn(async () => []),
    resolveRecordReport: vi.fn(async () => {}),
    ...overrides,
  };
}

async function openBilling(api: AdminApi) {
  render(<App api={api} />);
  fireEvent.click(await screen.findByRole('button', { name: 'Billing' }));
}

function rowOf(text: string) {
  return within(screen.getByText(text).closest('tr')!);
}

describe('billing', () => {
  it('lists cancellations with the Stripe id, UAE times and attempts', async () => {
    await openBilling(fakeApi());

    await screen.findByText('sub_stopped');
    const row = rowOf('sub_stopped');
    expect(row.getByText('11 Dec 2026, 00:05')).toBeTruthy();
    expect(row.getByText('Stopped 11 Dec 2026, 00:30')).toBeTruthy();
    expect(row.getByText('1')).toBeTruthy();
    expect(rowOf('sub_waiting').getByText('Waiting')).toBeTruthy();
  });

  it('marks a cancellation waiting more than 2 hours, with its error', async () => {
    const stuck = { ...waiting, subscriptionId: 'sub_stuck', queuedAt: minutesAgo(121), attempts: 3, lastError: 'rate_limit' };
    await openBilling(fakeApi({ listBillingStops: vi.fn(async () => [stuck]) }));

    await screen.findByText('sub_stuck');
    const status = rowOf('sub_stuck').getByText('Stuck. See runbook section 7');
    expect(status.className).toBe('problem');
    expect(rowOf('sub_stuck').getByText('rate_limit')).toBeTruthy();
  });

  it('does not mark a cancellation waiting under 2 hours', async () => {
    await openBilling(fakeApi({ listBillingStops: vi.fn(async () => [{ ...waiting, queuedAt: minutesAgo(119) }]) }));

    await screen.findByText('sub_waiting');
    expect(rowOf('sub_waiting').getByText('Waiting').className).toBe('');
  });

  it('lists payment events with the UAE time, type and id', async () => {
    await openBilling(fakeApi());

    await screen.findByText('evt_123');
    const row = rowOf('evt_123');
    expect(row.getByText('11 Dec 2026, 00:30')).toBeTruthy();
    expect(row.getByText('invoice.paid')).toBeTruthy();
  });

  it('says when there are none', async () => {
    await openBilling(
      fakeApi({ listBillingStops: vi.fn(async () => []), listPaymentEvents: vi.fn(async () => []) }),
    );

    expect(await screen.findByText('No cancellations in the last 30 days.')).toBeTruthy();
    expect(await screen.findByText('No payment events yet.')).toBeTruthy();
  });

  it('says when each list cannot be loaded, without details', async () => {
    await openBilling(
      fakeApi({
        listBillingStops: vi.fn(async () => {
          throw new Error('permission denied for table billing_stops');
        }),
        listPaymentEvents: vi.fn(async () => {
          throw new Error('permission denied for table payment_events');
        }),
      }),
    );

    expect(await screen.findByText('Could not load cancellations.')).toBeTruthy();
    expect(await screen.findByText('Could not load payment events.')).toBeTruthy();
    expect(screen.queryByText(/permission denied/)).toBeNull();
  });

  it('has nothing that changes data', async () => {
    await openBilling(fakeApi());

    const page = within(await screen.findByRole('region', { name: 'Billing' }));
    await page.findByText('sub_waiting');
    expect(page.queryAllByRole('button')).toHaveLength(0);
  });

  it('is not offered to gym owners', async () => {
    const api = fakeApi({ isAdmin: vi.fn(async () => false), isOwner: vi.fn(async () => true) });
    render(<App api={api} />);

    await screen.findByRole('heading', { name: 'Your gym visits' });
    expect(screen.queryByRole('button', { name: 'Billing' })).toBeNull();
    expect(api.listBillingStops).not.toHaveBeenCalled();
    expect(api.listPaymentEvents).not.toHaveBeenCalled();
  });
});

describe('stuck count in the menu', () => {
  const stuck = (id: string): BillingStop => ({ ...waiting, subscriptionId: id, queuedAt: minutesAgo(121) });

  it('shows how many cancellations are stuck, beside the menu item', async () => {
    const api = fakeApi({ listBillingStops: vi.fn(async () => [stuck('a'), stuck('b'), waiting, stopped]) });
    render(<App api={api} />);

    const button = await screen.findByRole('button', { name: 'Billing', description: '2 stuck' });
    expect(button.querySelector('.badge')?.textContent).toBe('2');
  });

  it('shows no count for entries under 2 hours or already stopped', async () => {
    const api = fakeApi({
      listBillingStops: vi.fn(async () => [{ ...waiting, queuedAt: minutesAgo(119) }, stopped]),
    });
    render(<App api={api} />);

    const button = await screen.findByRole('button', { name: 'Billing' });
    await vi.waitFor(() => expect(api.listBillingStops).toHaveBeenCalled());
    expect(button.querySelector('.badge')).toBeNull();
    expect(button.getAttribute('aria-describedby')).toBeNull();
  });

  it('leaves the count off if the list cannot be loaded, and the menu still works', async () => {
    const api = fakeApi({
      listBillingStops: vi.fn(async () => {
        throw new Error('permission denied');
      }),
    });
    render(<App api={api} />);

    const button = await screen.findByRole('button', { name: 'Billing' });
    await vi.waitFor(() => expect(api.listBillingStops).toHaveBeenCalled());
    expect(button.querySelector('.badge')).toBeNull();
    fireEvent.click(button);
    expect(await screen.findByText('Could not load cancellations.')).toBeTruthy();
  });

  it('shows the flagged visits count alongside it', async () => {
    const api = fakeApi({
      listBillingStops: vi.fn(async () => [stuck('a')]),
      listFlaggedVisits: vi.fn(async () => [
        { id: 'f1', partnerName: 'P', gymName: 'G', staffEmail: null, seenAt: minutesAgo(5), reason: 'expired' },
      ]),
    });
    render(<App api={api} />);

    await screen.findByRole('button', { name: 'Billing', description: '1 stuck' });
    await screen.findByRole('button', { name: 'Flagged visits', description: '1 waiting' });
  });
});
