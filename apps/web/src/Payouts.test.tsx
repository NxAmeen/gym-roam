import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, SettlementPartner, SettlementRun } from './api';
import { Settlements } from './Settlements';
import { isLtr, wholeText } from './test-text';

afterEach(() => {
  cleanup();
  vi.useRealTimers();
});

const approved: SettlementRun = {
  id: 'r1',
  status: 'approved',
  sharePercent: 70,
  periods: 2,
  periodsWithoutPrice: 0,
  periodsWithoutVisits: 0,
  collected: 600,
  gymsTotal: 420,
  platformKept: 180,
  correctionsTotal: 0,
  needsRecalculation: false,
};

const unpaid: SettlementPartner = {
  partnerId: 'p1',
  legalName: 'Partner One',
  paidVisits: 8,
  netAmount: 204.17,
  correctionsAmount: 0,
  settlementId: 's1',
  payoutId: null,
  paidOn: null,
  reference: null,
};

const paid: SettlementPartner = {
  ...unpaid,
  partnerId: 'p2',
  legalName: 'Partner Two',
  settlementId: 's2',
  payoutId: 'pay2',
  paidOn: '2026-12-05',
  reference: 'REF-2',
};

// Only what the Settlements screen uses.
function fakeApi(overrides: Partial<AdminApi> = {}): AdminApi {
  return {
    gymShare: vi.fn(async () => 70),
    settlementRun: vi.fn(async () => approved),
    settlementPartners: vi.fn(async () => [unpaid, paid]),
    listPartners: vi.fn(async () => []),
    listCorrections: vi.fn(async () => []),
    recordPayout: vi.fn(async () => {}),
    cancelPayout: vi.fn(async () => {}),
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
  await screen.findByText('Partner One');
}

describe('payouts', () => {
  it('shows which gyms are paid and which are not', async () => {
    await open(fakeApi());

    expect(screen.getByText('Not paid yet')).toBeTruthy();
    expect(screen.getByText(wholeText('Paid on 5 December 2026, reference REF-2'))).toBeTruthy();
    expect(isLtr(screen.getByText('REF-2'))).toBe(true);
  });

  it('records a payout with today in the UAE as the first date', async () => {
    // 21:30 UTC on 11 December is already 12 December in the UAE.
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(new Date('2026-12-11T21:30:00Z'));
    const api = fakeApi();
    await open(api);

    type('Bank reference for Partner One', '  REF-1 ');
    click('Record payout to Partner One');

    await waitFor(() =>
      expect(api.recordPayout).toHaveBeenCalledWith('s1', '2026-12-12', 'REF-1'),
    );
    await waitFor(() => expect(api.settlementPartners).toHaveBeenCalledTimes(2));
  });

  it('explains an account number and keeps what was typed', async () => {
    const api = fakeApi({ recordPayout: failing('looks_like_iban') });
    await open(api);

    type('Bank reference for Partner One', 'AE000000000000000000000');
    click('Record payout to Partner One');

    await screen.findByText(
      'That looks like an account number. Enter the transfer reference instead.',
    );
    expect(
      (screen.getByLabelText('Bank reference for Partner One') as HTMLInputElement).value,
    ).toBe('AE000000000000000000000');
  });

  it('explains a date outside the allowed days', async () => {
    await open(fakeApi({ recordPayout: failing('invalid_date') }));

    type('Bank reference for Partner One', 'REF-1');
    click('Record payout to Partner One');

    await screen.findByText('Choose a date from the approval day up to today.');
  });

  it('reloads when someone else recorded it first', async () => {
    const api = fakeApi({ recordPayout: failing('already_paid') });
    await open(api);

    type('Bank reference for Partner One', 'REF-1');
    click('Record payout to Partner One');

    await screen.findByText('That month is already recorded as paid.');
    await waitFor(() => expect(api.settlementPartners).toHaveBeenCalledTimes(2));
  });

  it('cancels only after a reason is given', async () => {
    const api = fakeApi();
    await open(api);

    click('Cancel payout to Partner Two');
    expect(api.cancelPayout).not.toHaveBeenCalled();
    type('Reason for cancelling the payout to Partner Two', ' Wrong reference ');
    click('Confirm cancel');

    await waitFor(() => expect(api.cancelPayout).toHaveBeenCalledWith('pay2', 'Wrong reference'));
  });

  it('stops the cancel reason at 200 characters', async () => {
    await open(fakeApi());

    click('Cancel payout to Partner Two');

    expect(
      screen
        .getByLabelText('Reason for cancelling the payout to Partner Two')
        .getAttribute('maxlength'),
    ).toBe('200');
  });

  it('explains an account number in the cancel reason', async () => {
    const api = fakeApi({ cancelPayout: failing('looks_like_iban') });
    await open(api);

    click('Cancel payout to Partner Two');
    type('Reason for cancelling the payout to Partner Two', 'Refund to GB82 WEST 1234 5698 7654 32');
    click('Confirm cancel');

    await screen.findByText(
      'That looks like an account number. Enter the transfer reference instead.',
    );
  });

  it('says when the cancel reason is too long', async () => {
    const api = fakeApi({ cancelPayout: failing('invalid_reason') });
    await open(api);

    click('Cancel payout to Partner Two');
    type('Reason for cancelling the payout to Partner Two', 'Wrong reference');
    click('Confirm cancel');

    await screen.findByText('Write a reason, up to 200 characters.');
  });

  it('can back out of cancelling', async () => {
    const api = fakeApi();
    await open(api);

    click('Cancel payout to Partner Two');
    click('Keep it');

    expect(screen.queryByRole('button', { name: 'Confirm cancel' })).toBeNull();
    expect(api.cancelPayout).not.toHaveBeenCalled();
  });

  it('offers no payout when corrections leave nothing to pay', async () => {
    const zero = { ...unpaid, netAmount: 0, correctionsAmount: -204.17 };
    await open(fakeApi({ settlementPartners: vi.fn(async () => [zero]) }));

    expect(screen.getByText('Nothing to pay')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Record payout to Partner One' })).toBeNull();
  });

  it('offers no payout while the month is a draft', async () => {
    const draft = vi.fn(async () => ({ ...approved, status: 'draft' as const }));
    await open(fakeApi({ settlementRun: draft }));

    expect(screen.queryByText('Not paid yet')).toBeNull();
    expect(screen.queryByRole('button', { name: 'Record payout to Partner One' })).toBeNull();
  });
});
