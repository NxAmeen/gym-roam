import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, Workout } from './api';
import { App } from './App';

afterEach(cleanup);

const pending: Workout = {
  id: 'w1',
  title: 'Test Starter',
  level: 'beginner',
  durationMin: 30,
  category: 'Strength',
  status: 'pending',
  source: 'own',
  exercises: [{ name: 'Squat', sets: 3, reps: '10' }],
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
    listWorkouts: vi.fn(async () => [pending]),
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

async function openWorkouts(api: AdminApi) {
  render(<App api={api} />);
  fireEvent.click(await screen.findByRole('button', { name: 'Workouts' }));
}

describe('managing workouts', () => {
  it('lists workouts with their exercises and status', async () => {
    await openWorkouts(fakeApi());

    const region = within(await screen.findByRole('region', { name: 'Test Starter' }));
    expect(region.getByText('pending')).toBeTruthy();
    expect(region.getByText('Strength, beginner, 30 min, own')).toBeTruthy();
    expect(region.getByText('Squat: 3 x 10')).toBeTruthy();
  });

  it('says when there are none', async () => {
    await openWorkouts(fakeApi({ listWorkouts: vi.fn(async () => []) }));

    await screen.findByText('No workouts yet.');
  });

  it('adds a workout with two exercises', async () => {
    const api = fakeApi();
    await openWorkouts(api);
    await screen.findByRole('region', { name: 'Test Starter' });

    type('Title', 'Easy cardio');
    type('Level', 'intermediate');
    type('Minutes', '20');
    type('Category', 'Cardio');
    type('Exercise 1 name', 'Walk');
    type('Exercise 1 sets', '1');
    type('Exercise 1 reps', '10 minutes');
    click('Add exercise');
    type('Exercise 2 name', 'Cycle');
    type('Exercise 2 sets', '2');
    type('Exercise 2 reps', '5 minutes');
    click('Save workout');

    await waitFor(() =>
      expect(api.addWorkout).toHaveBeenCalledWith({
        title: 'Easy cardio',
        level: 'intermediate',
        durationMin: 20,
        category: 'Cardio',
        source: 'own',
        exercises: [
          { name: 'Walk', sets: 1, reps: '10 minutes' },
          { name: 'Cycle', sets: 2, reps: '5 minutes' },
        ],
      }),
    );
    await waitFor(() => expect(api.listWorkouts).toHaveBeenCalledTimes(2));
    expect((screen.getByLabelText('Title') as HTMLInputElement).value).toBe('');
  });

  it('approves a pending workout', async () => {
    const api = fakeApi();
    await openWorkouts(api);
    await screen.findByRole('region', { name: 'Test Starter' });

    click('Approve Test Starter');

    await waitFor(() => expect(api.setWorkoutStatus).toHaveBeenCalledWith('w1', 'approved'));
  });

  it('hides an approved workout', async () => {
    const api = fakeApi({
      listWorkouts: vi.fn(async () => [{ ...pending, status: 'approved' as const }]),
    });
    await openWorkouts(api);
    await screen.findByRole('region', { name: 'Test Starter' });

    click('Hide Test Starter');

    await waitFor(() => expect(api.setWorkoutStatus).toHaveBeenCalledWith('w1', 'hidden'));
  });

  it('explains why a workout was refused and keeps what was typed', async () => {
    const api = fakeApi({
      addWorkout: vi.fn(async () => {
        throw { message: 'exercises_required' };
      }),
    });
    await openWorkouts(api);
    await screen.findByRole('region', { name: 'Test Starter' });

    type('Title', 'X');
    type('Minutes', '10');
    type('Category', 'Core');
    type('Exercise 1 name', ' ');
    type('Exercise 1 reps', '1');
    click('Save workout');

    await screen.findByText('Add at least one exercise, each with a name and reps.');
    expect((screen.getByLabelText('Title') as HTMLInputElement).value).toBe('X');
  });

  const value = (label: string) => (screen.getByLabelText(label) as HTMLInputElement).value;

  async function startEditing(api: AdminApi) {
    await openWorkouts(api);
    await screen.findByRole('region', { name: 'Test Starter' });
    click('Edit Test Starter');
  }

  it('fills the form with the workout being edited', async () => {
    await startEditing(fakeApi());

    expect(value('Title')).toBe('Test Starter');
    expect(value('Minutes')).toBe('30');
    expect(value('Category')).toBe('Strength');
    expect(value('Exercise 1 name')).toBe('Squat');
    expect(value('Exercise 1 sets')).toBe('3');
    expect(value('Exercise 1 reps')).toBe('10');
    expect(screen.getByText(/back to pending until you approve it again/)).toBeTruthy();
  });

  it('saves changes to that workout instead of adding a new one', async () => {
    const api = fakeApi();
    await startEditing(api);

    type('Title', 'Better Starter');
    type('Exercise 1 reps', '12');
    click('Save changes');

    await waitFor(() =>
      expect(api.updateWorkout).toHaveBeenCalledWith('w1', {
        title: 'Better Starter',
        level: 'beginner',
        durationMin: 30,
        category: 'Strength',
        source: 'own',
        exercises: [{ name: 'Squat', sets: 3, reps: '12' }],
      }),
    );
    expect(api.addWorkout).not.toHaveBeenCalled();
    await screen.findByRole('button', { name: 'Save workout' });
    expect(value('Title')).toBe('');
  });

  it('cancels editing without saving', async () => {
    const api = fakeApi();
    await startEditing(api);

    click('Cancel');

    expect(value('Title')).toBe('');
    expect(screen.getByRole('button', { name: 'Save workout' })).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Cancel' })).toBeNull();
    expect(api.updateWorkout).not.toHaveBeenCalled();
  });

  it('stays in editing when the change is refused', async () => {
    const api = fakeApi({
      updateWorkout: vi.fn(async () => {
        throw { message: 'name_required' };
      }),
    });
    await startEditing(api);

    type('Title', ' ');
    click('Save changes');

    await screen.findByText('Add a title and a category.');
    expect(screen.getByRole('button', { name: 'Save changes' })).toBeTruthy();
    expect(value('Exercise 1 name')).toBe('Squat');
  });

  it('shows a message without the raw error when loading fails', async () => {
    await openWorkouts(
      fakeApi({
        listWorkouts: vi.fn(async () => {
          throw new Error('permission denied for table workouts');
        }),
      }),
    );

    await screen.findByText('Could not load the workouts.');
    expect(screen.queryByText(/permission denied/)).toBeNull();
  });
});
