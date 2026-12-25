import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, Location, Partner } from './api';
import { App } from './App';

afterEach(cleanup);

const partner: Partner = {
  id: 'p1',
  legalName: 'Test Fitness',
  status: 'pending',
  tradeLicenceNumber: null,
  contactName: null,
  contactEmail: null,
  contactPhone: null,
};

const branch: Location = {
  id: 'l1',
  partnerId: 'p1',
  name: 'Test Branch',
  emirate: 'Dubai',
  address: '1 Test Street',
  status: 'pending',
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
    listPartners: vi.fn(async () => [partner]),
    listLocations: vi.fn(async () => [branch]),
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

const business = () => screen.findByRole('region', { name: 'Test Fitness' });

describe('signing in', () => {
  it('shows the sign-in form to a signed-out visitor, and no gym data', async () => {
    const api = fakeApi({ hasSession: vi.fn(async () => false) });
    render(<App api={api} />);

    await screen.findByRole('button', { name: 'Sign in' });
    expect(api.listPartners).not.toHaveBeenCalled();
  });

  it('shows a generic message when sign-in fails', async () => {
    const api = fakeApi({
      hasSession: vi.fn(async () => false),
      signIn: vi.fn(async () => {
        throw new Error('invalid login credentials');
      }),
    });
    render(<App api={api} />);
    await screen.findByRole('button', { name: 'Sign in' });

    type('Email', 'a@example.test');
    type('Password', 'wrong-password');
    click('Sign in');

    await screen.findByText('Sign-in failed. Check your email and password.');
    expect(screen.queryByText(/invalid login/)).toBeNull();
  });

  it('refuses an account that is neither administrator nor owner', async () => {
    const api = fakeApi({ isAdmin: vi.fn(async () => false) });
    render(<App api={api} />);

    await screen.findByText('This account is not an administrator or a gym owner.');
    expect(api.listPartners).not.toHaveBeenCalled();
    click('Sign out');
    expect(api.signOut).toHaveBeenCalled();
  });

  it('returns to the sign-in form when the sign-in ends by itself', async () => {
    let end = () => {};
    const api = fakeApi({
      onSignedOut: vi.fn((callback: () => void) => {
        end = callback;
        return () => {};
      }),
    });
    render(<App api={api} />);
    await business();

    act(() => end());

    await screen.findByRole('button', { name: 'Sign in' });
    expect(screen.queryByText('Test Fitness')).toBeNull();
  });

  it('offers to try again when the server does not answer, and can still sign out', async () => {
    let up = false;
    const api = fakeApi({
      isAdmin: vi.fn(async () => {
        if (!up) throw new Error('no connection');
        return true;
      }),
    });
    render(<App api={api} />);

    await screen.findByText('Could not open the dashboard. Check your connection.');
    expect(screen.getByRole('button', { name: 'Sign out' })).toBeTruthy();
    up = true;
    click('Try again');

    await business();
  });
});

describe('managing gyms', () => {
  it('lists businesses with their branches', async () => {
    render(<App api={fakeApi()} />);

    const region = within(await business());
    expect(region.getByText('Test Branch')).toBeTruthy();
    expect(region.getByText('Dubai, 1 Test Street')).toBeTruthy();
  });

  it('adds a business and reloads the list', async () => {
    const api = fakeApi();
    render(<App api={api} />);
    await business();

    type('Business name', 'New Gym Co');
    click('Add business');

    await waitFor(() => expect(api.addPartner).toHaveBeenCalledWith('New Gym Co'));
    await waitFor(() => expect(api.listPartners).toHaveBeenCalledTimes(2));
  });

  it('saves licence and contact details', async () => {
    const api = fakeApi();
    render(<App api={api} />);
    await business();

    type('Trade licence number', 'LIC-1');
    type('Contact name', 'Contact Person');
    type('Contact email', 'c@example.test');
    click('Save details');

    await waitFor(() =>
      expect(api.saveDetails).toHaveBeenCalledWith('p1', {
        tradeLicenceNumber: 'LIC-1',
        contactName: 'Contact Person',
        contactEmail: 'c@example.test',
        contactPhone: '',
      }),
    );
  });

  it('explains why activation was refused', async () => {
    const api = fakeApi({
      setPartnerStatus: vi.fn(async () => {
        throw { message: 'details_required' };
      }),
    });
    render(<App api={api} />);
    await business();

    click('Activate Test Fitness');

    await screen.findByText('Add a licence number, a contact name, and an email or phone first.');
  });

  it('approves a branch', async () => {
    const api = fakeApi();
    render(<App api={api} />);
    await business();

    click('Approve Test Branch');

    await waitFor(() => expect(api.setLocationStatus).toHaveBeenCalledWith('l1', 'approved'));
  });

  it('adds a branch to a business', async () => {
    const api = fakeApi();
    render(<App api={api} />);
    await business();

    type('Branch name', 'Marina');
    type('Emirate', 'Sharjah');
    type('Address', '2 Test Street');
    click('Add branch');

    await waitFor(() =>
      expect(api.addLocation).toHaveBeenCalledWith('p1', {
        name: 'Marina',
        emirate: 'Sharjah',
        address: '2 Test Street',
      }),
    );
  });

  it('shows a message without the raw error when loading fails', async () => {
    const api = fakeApi({
      listPartners: vi.fn(async () => {
        throw new Error('permission denied for table partners');
      }),
    });
    render(<App api={api} />);

    await screen.findByText('Could not load the gyms.');
    expect(screen.queryByText(/permission denied/)).toBeNull();
  });
});

describe('flagged visits count', () => {
  const flagged = (id: string) => ({
    id,
    partnerName: 'Test Fitness',
    gymName: 'Test Branch',
    staffEmail: null,
    seenAt: '2027-01-05T06:00:00Z',
    reason: 'membership_inactive',
  });

  it('shows how many flagged visits are waiting, beside the menu item', async () => {
    const api = fakeApi({ listFlaggedVisits: vi.fn(async () => [flagged('f1'), flagged('f2')]) });
    render(<App api={api} />);

    await screen.findByRole('button', { name: 'Flagged visits', description: '2 waiting' });
  });

  it('shows no count when nothing is waiting', async () => {
    render(<App api={fakeApi()} />);
    await business();

    const item = screen.getByRole('button', { name: 'Flagged visits' });
    expect(item.getAttribute('aria-describedby')).toBeNull();
  });

  it('leaves the count off when it cannot be loaded, and the menu still works', async () => {
    const api = fakeApi({
      listFlaggedVisits: vi
        .fn()
        .mockRejectedValueOnce(new Error('boom'))
        .mockResolvedValue([]),
    });
    render(<App api={api} />);
    await business();

    const item = screen.getByRole('button', { name: 'Flagged visits' });
    expect(item.getAttribute('aria-describedby')).toBeNull();
    expect(screen.queryByText(/boom/)).toBeNull();
    click('Flagged visits');
    expect(item.getAttribute('aria-current')).toBe('page');
  });

  it('does not ask a gym owner for flagged visits', async () => {
    const api = fakeApi({ isAdmin: vi.fn(async () => false), isOwner: vi.fn(async () => true) });
    render(<App api={api} />);
    await screen.findByRole('region', { name: 'Your branches' });

    expect(api.listFlaggedVisits).not.toHaveBeenCalled();
  });

  it('adds a business once when the button is clicked twice', async () => {
    const api = fakeApi();
    render(<App api={api} />);
    await business();
    type('Business name', 'New Gym');

    click('Add business');
    click('Add business');

    await waitFor(() =>
      expect(screen.getByLabelText<HTMLInputElement>('Business name').value).toBe(''),
    );
    expect(api.addPartner).toHaveBeenCalledTimes(1);
  });

  it('offers to try again when the gyms cannot load', async () => {
    let up = false;
    const api = fakeApi({
      listPartners: vi.fn(async () => {
        if (!up) throw new Error('down');
        return [partner];
      }),
    });
    render(<App api={api} />);
    await screen.findByText('Could not load the gyms.');

    up = true;
    click('Try again');

    await business();
  });

  it('says when there is no connection, not that the password is wrong', async () => {
    const api = fakeApi({
      hasSession: vi.fn(async () => false),
      signIn: vi.fn(async () => {
        throw Object.assign(new Error('fetch failed'), { name: 'AuthRetryableFetchError' });
      }),
    });
    render(<App api={api} />);
    await screen.findByRole('button', { name: 'Sign in' });
    type('Email', 'a@example.test');
    type('Password', 'right-password');
    click('Sign in');

    await screen.findByText('No connection. Try again.');
  });
});
