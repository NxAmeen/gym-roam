import { cleanup, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, OwnerCorrection, StatementLine } from './api';
import { OwnerStatements } from './OwnerStatements';
import { isLtr, wholeText } from './test-text';

afterEach(cleanup);

const line: StatementLine = {
  month: '2026-01-01',
  sharePercent: 70,
  partnerName: 'Test Fitness',
  locationId: 'l1',
  branchName: 'Marina',
  paidVisits: 7,
  amount: 180.84,
  paidOn: null,
  reference: null,
};

// The component only reads statements, so the fake has nothing else.
const fakeApi = (
  ownerStatements: AdminApi['ownerStatements'],
  corrections: OwnerCorrection[] = [],
) =>
  ({ ownerStatements, ownerCorrections: vi.fn(async () => corrections) }) as unknown as AdminApi;

const showing = (lines: StatementLine[], corrections: OwnerCorrection[] = []) =>
  render(<OwnerStatements api={fakeApi(vi.fn(async () => lines), corrections)} />);

const fix: OwnerCorrection = {
  month: '2026-01-01',
  sharePercent: 70,
  partnerName: 'Test Fitness',
  correctsMonth: '2025-12-01',
  amount: 25,
  reason: 'Visits missed',
  paidOn: null,
  reference: null,
};

describe('owner statements', () => {
  it('shows each branch, the total and the share used for a month', async () => {
    showing([line, { ...line, locationId: 'l2', branchName: 'JLT', paidVisits: 1, amount: 23.33 }]);

    const month = within(await screen.findByRole('table', { name: 'January 2026' }));
    expect(month.getByRole('row', { name: /Marina 7 AED 180\.84/ })).toBeTruthy();
    expect(month.getByRole('row', { name: /JLT 1 AED 23\.33/ })).toBeTruthy();
    expect(month.getByRole('row', { name: /Total 8 AED 204\.17/ })).toBeTruthy();
    expect(screen.getByText('Gyms’ share: 70%')).toBeTruthy();
  });

  it('keeps each month apart with its own share', async () => {
    showing([{ ...line, month: '2026-02-01', sharePercent: 65, amount: 195 }, line]);

    const february = within(await screen.findByRole('table', { name: 'February 2026' }));
    expect(february.getByRole('row', { name: /Total 7 AED 195\.00/ })).toBeTruthy();
    expect(screen.getByRole('table', { name: 'January 2026' })).toBeTruthy();
    expect(screen.getByText('Gyms’ share: 65%')).toBeTruthy();
    expect(screen.getByText('Gyms’ share: 70%')).toBeTruthy();
  });

  it('names the business when the owner has more than one', async () => {
    showing([line, { ...line, partnerName: 'Other Gyms', locationId: 'l9', branchName: 'Reem' }]);

    await screen.findByRole('table', { name: 'January 2026' });
    expect(screen.getByRole('row', { name: /Marina, Test Fitness/ })).toBeTruthy();
    expect(screen.getByRole('row', { name: /Reem, Other Gyms/ })).toBeTruthy();
  });

  it('says when a month is not paid yet', async () => {
    showing([line]);

    await screen.findByText('Not paid yet');
  });

  it('shows the date and reference of a payout once, not per branch', async () => {
    const paid = { ...line, paidOn: '2026-12-05', reference: 'REF-1' };
    showing([paid, { ...paid, locationId: 'l2', branchName: 'JLT' }]);

    await screen.findByText(wholeText('Paid on 5 December 2026, reference REF-1'));
    expect(isLtr(screen.getByText('REF-1'))).toBe(true);
    expect(screen.queryByText('Not paid yet')).toBeNull();
  });

  it('says which business was paid when the owner has more than one', async () => {
    showing([
      { ...line, paidOn: '2026-12-05', reference: 'REF-1' },
      { ...line, partnerName: 'Other Gyms', locationId: 'l9', branchName: 'Reem' },
    ]);

    await screen.findByText(wholeText('Test Fitness: Paid on 5 December 2026, reference REF-1'));
    expect(screen.getByText('Other Gyms: Not paid yet')).toBeTruthy();
  });

  it('shows a correction and adds it to the total', async () => {
    showing([line], [fix]);

    const month = within(await screen.findByRole('table', { name: 'January 2026' }));
    expect(
      month.getByRole('row', { name: /Correction for December 2025: Visits missed \+AED 25\.00/ }),
    ).toBeTruthy();
    expect(month.getByRole('row', { name: /Total 7 AED 205\.84/ })).toBeTruthy();
  });

  it('shows a month that has a correction and no visits', async () => {
    showing([], [{ ...fix, month: '2026-03-01' }]);

    const month = within(await screen.findByRole('table', { name: 'March 2026' }));
    expect(month.getByRole('row', { name: /Total 0 AED 25\.00/ })).toBeTruthy();
    expect(screen.getByText('Not paid yet')).toBeTruthy();
  });

  it('says there is nothing to pay when a deduction takes it all', async () => {
    showing([line], [{ ...fix, amount: -180.84, reason: 'Counted twice' }]);

    await screen.findByText('Nothing to pay');
  });

  it('explains how visits are counted', async () => {
    showing([line]);

    await screen.findByText(/membership periods that ended in it/);
    expect(screen.getByText(/one paid visit per member, per branch, per UAE day/)).toBeTruthy();
  });

  it('says when no month is approved yet', async () => {
    showing([]);

    await screen.findByText('No approved months yet.');
  });

  it('shows a message without the raw error when loading fails', async () => {
    const failing = vi.fn(async () => {
      throw new Error('permission denied for table settlement_lines');
    });
    render(<OwnerStatements api={fakeApi(failing)} />);

    await screen.findByText('Could not load your statements.');
    expect(screen.queryByText(/permission denied/)).toBeNull();
  });
});
