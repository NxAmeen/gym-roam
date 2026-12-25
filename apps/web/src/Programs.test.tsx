import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, Program, Workout } from './api';
import { App } from './App';

afterEach(cleanup);

const workout = (id: string, title: string, status: Workout['status'] = 'approved'): Workout => ({
  id,
  title,
  status,
  level: 'beginner',
  durationMin: 20,
  category: 'Strength',
  source: 'own',
  exercises: [{ name: 'Squat', sets: 3, reps: '10' }],
});

const squats = workout('w1', 'Squats');
const cardio = workout('w2', 'Easy cardio');
const stretch = workout('w3', 'Stretch', 'pending');

const starter: Program = {
  id: 'p1',
  title: 'Starter Plan',
  level: 'beginner',
  source: 'own',
  weeks: 2,
  status: 'pending',
  workouts: [
    { week: 1, position: 1, workoutId: 'w1', title: 'Squats', status: 'approved' },
    { week: 1, position: 2, workoutId: 'w2', title: 'Easy cardio', status: 'approved' },
    { week: 2, position: 1, workoutId: 'w1', title: 'Squats', status: 'approved' },
  ],
  waitingOn: [],
};

const waiting: Program = {
  id: 'p2',
  title: 'Waiting Plan',
  level: 'beginner',
  source: 'own',
  weeks: 1,
  status: 'pending',
  workouts: [{ week: 1, position: 1, workoutId: 'w3', title: 'Stretch', status: 'pending' }],
  waitingOn: ['Stretch'],
};

function fakeApi(overrides: Partial<AdminApi> = {}): AdminApi {
  return {
    hasSession: vi.fn(async () => true),
    onSignedOut: vi.fn(() => () => {}),
    secondStep: vi.fn(async () => ({ needed: 'none' as const })),
    isAdmin: vi.fn(async () => true),
    isOwner: vi.fn(async () => false),
    listPartners: vi.fn(async () => []),
    listLocations: vi.fn(async () => []),
    listOwners: vi.fn(async () => []),
    listStaff: vi.fn(async () => []),
    listFlaggedVisits: vi.fn(async () => []),
    listBillingStops: vi.fn(async () => []),
    listPaymentEvents: vi.fn(async () => []),
    listWorkouts: vi.fn(async () => [squats, cardio, stretch]),
    listPrograms: vi.fn(async () => [starter, waiting]),
    addProgram: vi.fn(async () => {}),
    updateProgram: vi.fn(async () => {}),
    setProgramStatus: vi.fn(async () => {}),
    listRecordReports: vi.fn(async () => []),
    resolveRecordReport: vi.fn(async () => {}),
    ...overrides,
  } as unknown as AdminApi;
}

const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }));
const choose = (label: string, value: string) =>
  fireEvent.change(screen.getByLabelText(label), { target: { value } });

async function open(api: AdminApi) {
  render(<App api={api} />);
  fireEvent.click(await screen.findByRole('button', { name: 'Programs' }));
  return screen.findByRole('region', { name: 'Starter Plan' });
}

describe('programs on the dashboard', () => {
  it('lists each program with its status and workouts week by week', async () => {
    const region = within(await open(fakeApi()));

    expect(region.getByText('pending')).toBeTruthy();
    expect(region.getByText('beginner, 2 weeks, own')).toBeTruthy();
    expect(region.getByRole('heading', { name: 'Week 1' })).toBeTruthy();
    expect(region.getByRole('heading', { name: 'Week 2' })).toBeTruthy();
    expect(region.getAllByText('Squats')).toHaveLength(2);
  });

  it('says which workouts a program is waiting on', async () => {
    await open(fakeApi());

    const region = within(screen.getByRole('region', { name: 'Waiting Plan' }));
    expect(region.getByText('Waiting on: Stretch. Approve those workouts first.')).toBeTruthy();
  });

  it('approves a program and reloads the list', async () => {
    const api = fakeApi();
    await open(api);

    click('Approve Starter Plan');

    await waitFor(() => expect(api.setProgramStatus).toHaveBeenCalledWith('p1', 'approved'));
    await waitFor(() => expect(api.listPrograms).toHaveBeenCalledTimes(2));
  });

  it('hides an approved program', async () => {
    const api = fakeApi({
      listPrograms: vi.fn(async () => [{ ...starter, status: 'approved' as const }]),
    });
    await open(api);

    click('Hide Starter Plan');

    await waitFor(() => expect(api.setProgramStatus).toHaveBeenCalledWith('p1', 'hidden'));
  });

  it('explains a refused approval', async () => {
    const api = fakeApi({
      setProgramStatus: vi.fn(async () => {
        throw { message: 'workouts_not_approved' };
      }),
    });
    await open(api);

    click('Approve Waiting Plan');

    await screen.findByText('Approve every workout in this program first.');
  });

  it('adds a program week by week', async () => {
    const api = fakeApi();
    await open(api);

    fireEvent.change(screen.getByLabelText('Title'), { target: { value: 'New Plan' } });
    choose('Week 1 workout 1', 'w1');
    click('Add workout to week 1');
    choose('Week 1 workout 2', 'w2');
    click('Add week');
    choose('Week 2 workout 1', 'w2');
    click('Save program');

    await waitFor(() =>
      expect(api.addProgram).toHaveBeenCalledWith({
        title: 'New Plan',
        level: 'beginner',
        source: 'own',
        weeks: [['w1', 'w2'], ['w2']],
      }),
    );
  });

  it('removes a week and a workout from the form', async () => {
    const api = fakeApi();
    await open(api);

    fireEvent.change(screen.getByLabelText('Title'), { target: { value: 'New Plan' } });
    choose('Week 1 workout 1', 'w1');
    click('Add workout to week 1');
    choose('Week 1 workout 2', 'w2');
    click('Remove week 1 workout 1');
    click('Add week');
    click('Remove week 2');
    click('Save program');

    await waitFor(() =>
      expect(api.addProgram).toHaveBeenCalledWith(expect.objectContaining({ weeks: [['w2']] })),
    );
  });

  it('asks for a workout in every place before saving', async () => {
    const api = fakeApi();
    await open(api);

    fireEvent.change(screen.getByLabelText('Title'), { target: { value: 'New Plan' } });
    click('Save program');

    await screen.findByText('Choose a workout in every place.');
    expect(api.addProgram).not.toHaveBeenCalled();
  });

  it('edits a program, which sends it back to pending', async () => {
    const api = fakeApi();
    await open(api);

    click('Edit Starter Plan');
    expect(
      screen.getByText('Saving sends this program back to pending until you approve it again.'),
    ).toBeTruthy();
    expect((screen.getByLabelText('Week 1 workout 2') as HTMLSelectElement).value).toBe('w2');
    fireEvent.change(screen.getByLabelText('Title'), { target: { value: 'Starter Plan 2' } });
    click('Save changes');

    await waitFor(() =>
      expect(api.updateProgram).toHaveBeenCalledWith('p1', {
        title: 'Starter Plan 2',
        level: 'beginner',
        source: 'own',
        weeks: [['w1', 'w2'], ['w1']],
      }),
    );
  });

  it('shows a message without the raw error when loading fails', async () => {
    const api = fakeApi({
      listPrograms: vi.fn(async () => {
        throw new Error('permission denied for table programs');
      }),
    });
    render(<App api={api} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Programs' }));

    await screen.findByText('Could not load the programs.');
    expect(screen.queryByText(/permission denied/)).toBeNull();
  });
});
