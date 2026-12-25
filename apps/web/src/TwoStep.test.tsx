import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, SecondStep } from './api';
import { App } from './App';

afterEach(cleanup);

const setup = { factorId: 'f-new', qrCode: 'data:image/svg+xml;utf-8,<svg/>', secret: 'TESTSECRET' };

// The second step is needed until a code has been accepted.
function fakeApi(step: SecondStep, overrides: Partial<AdminApi> = {}): AdminApi {
  let passed = false;
  return {
    hasSession: vi.fn(async () => true),
    signIn: vi.fn(async () => {}),
    signOut: vi.fn(async () => {}),
    onSignedOut: vi.fn(() => () => {}),
    secondStep: vi.fn(async (): Promise<SecondStep> => (passed ? { needed: 'none' } : step)),
    startSetup: vi.fn(async () => setup),
    verifyCode: vi.fn(async () => {
      passed = true;
    }),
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

describe('two-step sign-in', () => {
  it('asks a new admin to set it up before showing any data', async () => {
    const api = fakeApi({ needed: 'setup' });
    render(<App api={api} />);

    await screen.findByRole('button', { name: 'Set up authenticator app' });
    expect(api.listPartners).not.toHaveBeenCalled();
    expect(api.startSetup).not.toHaveBeenCalled();
  });

  it('shows the QR code and key, then opens the dashboard after a code', async () => {
    const api = fakeApi({ needed: 'setup' });
    render(<App api={api} />);
    await screen.findByRole('button', { name: 'Set up authenticator app' });

    click('Set up authenticator app');
    const image = await screen.findByRole('img', { name: 'QR code for your authenticator app' });
    expect(image.getAttribute('src')).toBe(setup.qrCode);
    expect(screen.getByText('TESTSECRET').getAttribute('dir')).toBe('ltr');
    expect(screen.getByLabelText('6-digit code').getAttribute('dir')).toBe('ltr');

    type('6-digit code', '123 456');
    click('Confirm code');

    await waitFor(() => expect(api.verifyCode).toHaveBeenCalledWith('f-new', '123456'));
    await screen.findByRole('button', { name: 'Add business' });
  });

  it('asks a returning owner only for the code', async () => {
    const api = fakeApi(
      { needed: 'code', factorId: 'f-old' },
      { isAdmin: vi.fn(async () => false), isOwner: vi.fn(async () => true) },
    );
    render(<App api={api} />);
    await screen.findByLabelText('6-digit code');
    expect(screen.queryByRole('img')).toBeNull();
    expect(api.ownerLocations).not.toHaveBeenCalled();

    type('6-digit code', '654321');
    click('Confirm code');

    await waitFor(() => expect(api.verifyCode).toHaveBeenCalledWith('f-old', '654321'));
    await screen.findByRole('region', { name: 'Your branches' });
  });

  it('refuses a wrong code with a plain message', async () => {
    const api = fakeApi(
      { needed: 'code', factorId: 'f-old' },
      {
        verifyCode: vi.fn(async () => {
          throw new Error('Invalid TOTP code entered');
        }),
      },
    );
    render(<App api={api} />);
    await screen.findByLabelText('6-digit code');

    type('6-digit code', '000000');
    click('Confirm code');

    await screen.findByText('That code did not work. Check the app and try again.');
    expect(screen.queryByText(/TOTP/)).toBeNull();
    expect(api.listPartners).not.toHaveBeenCalled();
  });

  it('says when setup cannot start', async () => {
    const api = fakeApi(
      { needed: 'setup' },
      {
        startSetup: vi.fn(async () => {
          throw new Error('MFA enroll is disabled');
        }),
      },
    );
    render(<App api={api} />);
    await screen.findByRole('button', { name: 'Set up authenticator app' });

    click('Set up authenticator app');

    await screen.findByText('Could not start setup. Try again.');
  });

  it('can sign out from the code screen', async () => {
    const api = fakeApi({ needed: 'code', factorId: 'f-old' });
    render(<App api={api} />);
    await screen.findByLabelText('6-digit code');

    click('Sign out');

    await screen.findByRole('button', { name: 'Sign in' });
    expect(api.signOut).toHaveBeenCalled();
  });

  it('does not ask an account with no dashboard access', async () => {
    const api = fakeApi({ needed: 'setup' }, { isAdmin: vi.fn(async () => false) });
    render(<App api={api} />);

    await screen.findByText('This account is not an administrator or a gym owner.');
    expect(api.secondStep).not.toHaveBeenCalled();
  });
});
