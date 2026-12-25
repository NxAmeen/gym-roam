import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, Correction, Partner, SettlementRun } from './api';
import { NoAnswer, noAnswerText } from './api';
import { Settlements } from './Settlements';
import { isLtr, wholeText } from './test-text';

afterEach(cleanup);

const draft: SettlementRun = {
  id: 'r2',
  status: 'draft',
  sharePercent: 70,
  periods: 1,
  periodsWithoutPrice: 0,
  periodsWithoutVisits: 0,
  collected: 100,
  gymsTotal: 70,
  platformKept: 5,
  correctionsTotal: 25,
  needsRecalculation: false,
};

const partner: Partner = {
  id: 'p1',
  legalName: 'Partner One',
  status: 'active',
  tradeLicenceNumber: null,
  contactName: null,
  contactEmail: null,
  contactPhone: null,
};

const waiting: Correction = {
  id: 'c1',
  partnerId: 'p1',
  legalName: 'Partner One',
  correctsMonth: '2026-10-01',
  amount: 25,
  reason: 'Visits missed',
  used: 0,
  waiting: 25,
  withdrawn: false,
};

// Only what the Settlements screen uses.
function fakeApi(overrides: Partial<AdminApi> = {}): AdminApi {
  return {
    gymShare: vi.fn(async () => 70),
    settlementRun: vi.fn(async () => draft),
    settlementPartners: vi.fn(async () => [
      {
        partnerId: 'p1',
        legalName: 'Partner One',
        paidVisits: 1,
        netAmount: 95,
        correctionsAmount: 25,
        settlementId: 's1',
        payoutId: null,
        paidOn: null,
        reference: null,
      },
    ]),
    listPartners: vi.fn(async () => [partner]),
    listCorrections: vi.fn(async () => [waiting]),
    addCorrection: vi.fn(async () => {}),
    withdrawCorrection: vi.fn(async () => {}),
    ...overrides,
  } as unknown as AdminApi;
}

const type = (label: string, value: string) =>
  fireEvent.change(screen.getByLabelText(label), { target: { value } });
const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }));
const failing = (code: string) =>
  vi.fn(async () => {
    throw { message: code };
  });

async function open(api: AdminApi) {
  render(<Settlements api={api} />);
  await screen.findByText(wholeText('Partner One, October 2026: +AED 25.00. Visits missed'));
  await screen.findByRole('option', { name: 'Partner One' });
  await screen.findByText('Gyms’ share (%)');
  await screen.findByRole('table');
}

function fill() {
  type('Gym business', 'p1');
  type('Month that was wrong', '2026-10');
  type('Amount in AED (minus to take back)', '-12.50');
  type('Reason (the gym reads this)', '  Counted twice ');
}

describe('corrections', () => {
  it('lists a waiting correction', async () => {
    await open(fakeApi());

    expect(screen.getByText('Waiting')).toBeTruthy();
  });

  it('shows the corrections in the month and in each gym’s amount', async () => {
    await open(fakeApi());

    expect(screen.getByText(wholeText('Corrections: +AED 25.00'))).toBeTruthy();
    expect(screen.getAllByText('+AED 25.00').every(isLtr)).toBe(true);
    expect(screen.getByRole('row', { name: /Partner One 1 \+AED 25\.00 AED 95\.00/ })).toBeTruthy();
  });

  it('adds a correction for the chosen gym and month', async () => {
    const api = fakeApi();
    await open(api);

    fill();
    click('Add correction');

    await waitFor(() =>
      expect(api.addCorrection).toHaveBeenCalledWith('p1', '2026-10-01', -12.5, 'Counted twice'),
    );
    await waitFor(() => expect(api.settlementRun).toHaveBeenCalledTimes(2));
  });

  it('warns not to name members', async () => {
    await open(fakeApi());

    expect(screen.getByText(/Never name a member/)).toBeTruthy();
  });

  it('explains a refusal and keeps what was typed', async () => {
    await open(fakeApi({ addCorrection: failing('too_much') }));

    fill();
    click('Add correction');

    await screen.findByText('That takes back more than the gym was owed for that month.');
    expect((screen.getByLabelText('Month that was wrong') as HTMLInputElement).value).toBe(
      '2026-10',
    );
  });

  it('withdraws after a reason is given', async () => {
    const api = fakeApi();
    await open(api);

    click('Withdraw correction for Partner One, October 2026');
    type('Reason for withdrawing', ' Typed wrong ');
    click('Confirm withdraw');

    await waitFor(() =>
      expect(api.withdrawCorrection).toHaveBeenCalledWith('c1', 'Typed wrong'),
    );
  });

  it('stops the withdraw reason at 200 characters', async () => {
    await open(fakeApi());

    click('Withdraw correction for Partner One, October 2026');

    expect(screen.getByLabelText('Reason for withdrawing').getAttribute('maxlength')).toBe('200');
  });

  it('explains an account number in the withdraw reason', async () => {
    await open(fakeApi({ withdrawCorrection: failing('looks_like_iban') }));

    click('Withdraw correction for Partner One, October 2026');
    type('Reason for withdrawing', 'Pay back to DE89 3704 0044 0532 0130 00');
    click('Confirm withdraw');

    await screen.findByText('That looks like an account number. Leave it out.');
  });

  it('offers no withdrawal once an approved month has used it', async () => {
    const used = { ...waiting, used: 25, waiting: 0 };
    await open(fakeApi({ listCorrections: vi.fn(async () => [used]) }));

    expect(screen.getByText('Used')).toBeTruthy();
    expect(screen.queryByRole('button', { name: /Withdraw/ })).toBeNull();
  });

  it('says how much of a deduction is still waiting', async () => {
    const part = { ...waiting, amount: -120, used: -95, waiting: -25 };
    render(<Settlements api={fakeApi({ listCorrections: vi.fn(async () => [part]) })} />);

    await screen.findByText(wholeText('Partly used, -AED 25.00 waiting'));
    expect(isLtr(screen.getByText('-AED 25.00'))).toBe(true);
  });

  it('asks for a new calculation before approval', async () => {
    const stale = { ...draft, needsRecalculation: true };
    await open(fakeApi({ settlementRun: vi.fn(async () => stale) }));

    expect(screen.getByText('Corrections changed. Calculate again before approving.')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Approve' })).toBeNull();
    expect(screen.getByRole('button', { name: 'Calculate again' })).toBeTruthy();
  });

  it('adds a correction once when the button is clicked twice', async () => {
    let finish = () => {};
    const api = fakeApi({
      addCorrection: vi.fn(() => new Promise<void>((resolve) => (finish = resolve))),
    });
    render(<Settlements api={api} />);
    await screen.findByRole('option', { name: 'Partner One' });
    type('Gym business', 'p1');
    type('Month that was wrong', '2026-10');
    type('Amount in AED (minus to take back)', '25');
    type('Reason (the gym reads this)', 'Visits missed');

    click('Add correction');
    click('Add correction');
    finish();

    await waitFor(() => expect(screen.getByLabelText<HTMLInputElement>('Reason (the gym reads this)').value).toBe(''));
    expect(api.addCorrection).toHaveBeenCalledTimes(1);
  });

  it('reloads and warns when it is not known whether a correction was saved', async () => {
    const saved: Correction[] = [];
    const api = fakeApi({
      listCorrections: vi.fn(async () => [...saved]),
      addCorrection: vi.fn(async () => {
        saved.push(waiting);
        throw new NoAnswer();
      }),
    });
    render(<Settlements api={api} />);
    await screen.findByRole('option', { name: 'Partner One' });
    type('Gym business', 'p1');
    type('Month that was wrong', '2026-10');
    type('Amount in AED (minus to take back)', '25');
    type('Reason (the gym reads this)', 'Visits missed');
    click('Add correction');

    await screen.findByText(noAnswerText);
    await screen.findByRole('button', { name: 'Withdraw correction for Partner One, October 2026' });
  });
});
