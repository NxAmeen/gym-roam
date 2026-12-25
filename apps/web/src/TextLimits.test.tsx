import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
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

// Only what these pages use.
function fakeApi(): AdminApi {
  return {
    hasSession: vi.fn(async () => true),
    onSignedOut: vi.fn(() => () => {}),
    secondStep: vi.fn(async () => ({ needed: 'none' as const })),
    isAdmin: vi.fn(async () => true),
    listPartners: vi.fn(async () => [partner]),
    listLocations: vi.fn(async () => [marina]),
    listOwners: vi.fn(async () => []),
    listStaff: vi.fn(async () => []),
    listWorkouts: vi.fn(async () => []),
    listPrograms: vi.fn(async () => []),
  } as unknown as AdminApi;
}

const limitOf = (label: string) =>
  (screen.getByLabelText(label) as HTMLInputElement).getAttribute('maxlength');

describe('text limits', () => {
  it('stops typing at the limits on the gyms page', async () => {
    render(<App api={fakeApi()} />);
    await screen.findByLabelText('Business name');

    expect(limitOf('Business name')).toBe('200');
    const gym = within(await screen.findByRole('region', { name: 'Test Fitness' }));
    expect(gym.getByLabelText('Trade licence number').getAttribute('maxlength')).toBe('50');
    expect(gym.getByLabelText('Contact name').getAttribute('maxlength')).toBe('100');
    expect(gym.getByLabelText('Contact email').getAttribute('maxlength')).toBe('254');
    expect(gym.getByLabelText('Contact phone').getAttribute('maxlength')).toBe('30');
    expect(gym.getByLabelText('Branch name').getAttribute('maxlength')).toBe('100');
    expect(gym.getByLabelText('Address').getAttribute('maxlength')).toBe('300');
  });

  it('stops typing at the limits on the workouts page', async () => {
    render(<App api={fakeApi()} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Workouts' }));
    await screen.findByLabelText('Category');

    expect(limitOf('Title')).toBe('100');
    expect(limitOf('Category')).toBe('50');
    expect(limitOf('Exercise 1 name')).toBe('100');
    expect(limitOf('Exercise 1 reps')).toBe('50');
  });

  it('stops typing at the limit on the programs page', async () => {
    render(<App api={fakeApi()} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Programs' }));
    await screen.findByLabelText('Title');

    expect(limitOf('Title')).toBe('100');
  });
});
