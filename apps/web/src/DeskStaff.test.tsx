import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, Location, Partner } from './api';
import { App } from './App';

afterEach(cleanup);

const partner: Partner = {
  id: 'p1',
  legalName: 'Test Fitness',
  status: 'active',
  tradeLicenceNumber: null,
  contactName: null,
  contactEmail: null,
  contactPhone: null,
};

const marina: Location = {
  id: 'l1',
  partnerId: 'p1',
  name: 'Marina',
  emirate: 'Dubai',
  address: '1 Test Street',
  status: 'approved',
};

// Only what the admin gyms page uses.
function fakeApi(overrides: Partial<AdminApi> = {}): AdminApi {
  return {
    hasSession: vi.fn(async () => true),
    onSignedOut: vi.fn(() => () => {}),
    secondStep: vi.fn(async () => ({ needed: 'none' as const })),
    isAdmin: vi.fn(async () => true),
    listPartners: vi.fn(async () => [partner]),
    listLocations: vi.fn(async () => [marina, { ...marina, id: 'l2', name: 'JLT' }]),
    listOwners: vi.fn(async () => []),
    listStaff: vi.fn(async () => [{ locationId: 'l1', userId: 'u1', email: 'desk@example.test' }]),
    addStaff: vi.fn(async () => {}),
    removeStaff: vi.fn(async () => {}),
    ...overrides,
  } as unknown as AdminApi;
}

const type = (label: string, value: string) =>
  fireEvent.change(screen.getByLabelText(label), { target: { value } });

const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

const branchOf = (text: string) =>
  screen.getByText(text).closest('[data-branch]')?.getAttribute('data-branch');

describe('desk staff', () => {
  it('lists each person under their own branch', async () => {
    render(<App api={fakeApi()} />);
    await screen.findByText('desk@example.test');

    expect(branchOf('desk@example.test')).toBe('l1');
    expect(branchOf('No desk staff yet.')).toBe('l2');
  });

  it('adds someone to a branch by email and reloads', async () => {
    const api = fakeApi();
    render(<App api={api} />);
    await screen.findByText('desk@example.test');

    type('Desk staff email for JLT', '  new@example.test ');
    click('Add staff to JLT');

    await waitFor(() => expect(api.addStaff).toHaveBeenCalledWith('l2', 'new@example.test'));
    await waitFor(() => expect(api.listStaff).toHaveBeenCalledTimes(2));
  });

  it('removes someone from a branch', async () => {
    const api = fakeApi();
    render(<App api={api} />);
    await screen.findByText('desk@example.test');

    click('Remove desk@example.test from the desk at Marina');

    await waitFor(() => expect(api.removeStaff).toHaveBeenCalledWith('l1', 'u1'));
  });

  it('explains an unknown email', async () => {
    const api = fakeApi({
      addStaff: vi.fn(async () => {
        throw { message: 'account_not_found' };
      }),
    });
    render(<App api={api} />);
    await screen.findByText('desk@example.test');

    type('Desk staff email for JLT', 'nobody@example.test');
    click('Add staff to JLT');

    await screen.findByText('No account has that email. Ask them to sign up in the app first.');
  });
});
