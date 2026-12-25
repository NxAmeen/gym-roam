import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, OwnerLocation, Partner } from './api';
import { App } from './App';

afterEach(cleanup);

const marina: OwnerLocation = {
  id: 'l1',
  partnerName: 'Test Fitness',
  name: 'Marina',
  emirate: 'Dubai',
  address: '1 Test Street',
  status: 'approved',
};

const partner: Partner = {
  id: 'p1',
  legalName: 'Test Fitness',
  status: 'active',
  tradeLicenceNumber: null,
  contactName: null,
  contactEmail: null,
  contactPhone: null,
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
    isAdmin: vi.fn(async () => false),
    listPartners: vi.fn(async () => [partner]),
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
    isOwner: vi.fn(async () => true),
    ownerLocations: vi.fn(async () => [marina]),
    visitCounts: vi.fn(async () => [
      { locationId: 'l1', day: '2027-01-05', visits: 2 },
      { locationId: 'l1', day: '2027-01-06', visits: 1 },
    ]),
    visitTimes: vi.fn(async () => ['2027-01-05T06:00:00Z', '2027-01-05T19:30:00Z']),
    listOwners: vi.fn(async () => [{ partnerId: 'p1', userId: 'u1', email: 'o@example.test' }]),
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
    ...overrides,
  };
}

const type = (label: string, value: string) =>
  fireEvent.change(screen.getByLabelText(label), { target: { value } });

const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

const branches = () => screen.findByRole('region', { name: 'Your branches' });

describe('gym owner', () => {
  it('sees their branches and none of the admin pages', async () => {
    const api = fakeApi();
    render(<App api={api} />);

    const region = within(await branches());
    expect(region.getByText('Marina')).toBeTruthy();
    expect(region.getByText('Test Fitness, Dubai, 1 Test Street')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Workouts' })).toBeNull();
    expect(api.listPartners).not.toHaveBeenCalled();
  });

  it('asks for the last 30 days at first', async () => {
    const api = fakeApi();
    render(<App api={api} />);
    await branches();

    await waitFor(() => expect(api.visitCounts).toHaveBeenCalled());
    const [from, to] = vi.mocked(api.visitCounts).mock.calls[0];
    expect((Date.parse(to) - Date.parse(from)) / 86_400_000).toBe(29);
  });

  it('shows visits per day with a total', async () => {
    render(<App api={fakeApi()} />);

    await screen.findByText('Total visits: 3');
    expect(screen.getByRole('row', { name: /2027-01-05 Marina 2/ })).toBeTruthy();
    expect(screen.getByRole('row', { name: /2027-01-06 Marina 1/ })).toBeTruthy();
  });

  it('totals visits per branch for the chosen dates', async () => {
    render(<App api={fakeApi()} />);

    const list = within(await screen.findByRole('list', { name: 'Visits per branch' }));
    expect(list.getByText('Marina')).toBeTruthy();
    expect(list.getByText('3 visits')).toBeTruthy();
  });

  it('draws one bar per day in the chosen dates, empty days included', async () => {
    const { container } = render(<App api={fakeApi()} />);
    await screen.findByText('Total visits: 3');

    type('From', '2027-01-04');
    type('To', '2027-01-07');
    click('Show visits');

    await waitFor(() => expect(container.querySelectorAll('.chart .bar')).toHaveLength(4));
    const chart = container.querySelector('.chart');
    // The table below is the readable version, so screen readers skip the picture.
    expect(chart?.getAttribute('aria-hidden')).toBe('true');
    const heights = [...container.querySelectorAll<HTMLElement>('.chart .bar')].map(
      (bar) => bar.style.height,
    );
    expect(heights).toEqual(['0%', '100%', '50%', '0%']);
  });

  it('asks for the chosen dates', async () => {
    const api = fakeApi();
    render(<App api={api} />);
    await screen.findByText('Total visits: 3');

    type('From', '2027-01-01');
    type('To', '2027-01-31');
    click('Show visits');

    await waitFor(() =>
      expect(api.visitCounts).toHaveBeenLastCalledWith('2027-01-01', '2027-01-31'),
    );
  });

  it('shows the times of a day in UAE time', async () => {
    const api = fakeApi();
    render(<App api={api} />);
    await screen.findByText('Total visits: 3');

    click('Times for Marina on 2027-01-05');

    await screen.findByText('10:00, 23:30');
    expect(api.visitTimes).toHaveBeenCalledWith('l1', '2027-01-05');
  });

  it('says when there are no visits', async () => {
    render(<App api={fakeApi({ visitCounts: vi.fn(async () => []) })} />);

    await screen.findByText('No visits in these dates.');
  });

  it('explains a bad date range', async () => {
    const api = fakeApi({
      visitCounts: vi.fn(async () => {
        throw { message: 'bad_range' };
      }),
    });
    render(<App api={api} />);

    await screen.findByText('Choose an end date after the start, at most 92 days apart.');
  });

  it('shows a message without the raw error when loading fails', async () => {
    const api = fakeApi({
      ownerLocations: vi.fn(async () => {
        throw new Error('permission denied for table check_ins');
      }),
    });
    render(<App api={api} />);

    await screen.findByText('Could not load your branches.');
    expect(screen.queryByText(/permission denied/)).toBeNull();
  });
});

describe('administrator managing owners', () => {
  const asAdmin = (overrides: Partial<AdminApi> = {}) =>
    fakeApi({ isAdmin: vi.fn(async () => true), ...overrides });

  it('adds an owner by email', async () => {
    const api = asAdmin();
    render(<App api={api} />);
    await screen.findByText('o@example.test');

    type('Owner email', 'new@example.test');
    click('Add owner');

    await waitFor(() => expect(api.addOwner).toHaveBeenCalledWith('p1', 'new@example.test'));
    await waitFor(() => expect(api.listOwners).toHaveBeenCalledTimes(2));
  });

  it('removes an owner', async () => {
    const api = asAdmin();
    render(<App api={api} />);
    await screen.findByText('o@example.test');

    click('Remove o@example.test from Test Fitness');

    await waitFor(() => expect(api.removeOwner).toHaveBeenCalledWith('p1', 'u1'));
  });

  it('explains an unknown email', async () => {
    const api = asAdmin({
      addOwner: vi.fn(async () => {
        throw { message: 'account_not_found' };
      }),
    });
    render(<App api={api} />);
    await screen.findByText('o@example.test');

    type('Owner email', 'nobody@example.test');
    click('Add owner');

    await screen.findByText('No account has that email. Ask them to sign up in the app first.');
  });
});
