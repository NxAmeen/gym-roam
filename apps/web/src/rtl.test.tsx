import { readFileSync } from 'node:fs';

import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

import type { AdminApi, SettlementPartner } from './api';
import { Billing } from './Billing';
import { Field } from './Field';
import { Flagged } from './Flagged';
import { PayoutCell } from './PayoutCell';
import { isLtr } from './test-text';

// The dashboard must mirror for Arabic later (CLAUDE.md, section 2).

afterEach(cleanup);


describe('styles mirror for right-to-left', () => {
  // Read from disk: the test runner hands CSS imports over empty. Tests run in apps/web.
  const css = readFileSync('src/styles.css', 'utf8').replace(
    /\/\*[\s\S]*?\*\//g,
    '',
  );

  it('reads the real stylesheet', () => {
    expect(css).toContain('.badge');
  });

  it('use start and end, never left or right', () => {
    const physical = css.match(
      /(margin|padding|border)-(left|right)|text-align:\s*(left|right)|float:\s*(left|right)|(^|[\s;{])(left|right):/gm,
    );
    expect(physical).toBeNull();
  });

  it('keep left-to-right values in one piece', () => {
    expect(css).toMatch(/bdi\[dir='ltr'\]\s*\{[^}]*white-space:\s*nowrap/);
  });
});

describe('values stay left-to-right in a right-to-left page', () => {
  it('sets email, password, number and phone boxes left-to-right', () => {
    for (const type of ['email', 'password', 'number', 'tel']) {
      render(<Field label={type} type={type} value="" onChange={() => {}} />);
      expect(screen.getByLabelText(type).getAttribute('dir')).toBe('ltr');
    }
  });

  it('sets a text box left-to-right only when asked', () => {
    render(<Field label="Reference" ltr value="" onChange={() => {}} />);
    render(<Field label="Name" value="" onChange={() => {}} />);
    expect(screen.getByLabelText('Reference').getAttribute('dir')).toBe('ltr');
    expect(screen.getByLabelText('Name').getAttribute('dir')).toBeNull();
  });

  it('keeps Stripe ids left-to-right', async () => {
    const api = {
      listBillingStops: vi.fn(async () => [
        { subscriptionId: 'sub_1', queuedAt: new Date().toISOString(), stoppedAt: null, attempts: 0, lastError: null },
      ]),
      listPaymentEvents: vi.fn(async () => [
        { id: 'evt_1', type: 'invoice.paid', receivedAt: new Date().toISOString() },
      ]),
    } as unknown as AdminApi;
    render(<Billing api={api} />);

    expect(isLtr(await screen.findByText('sub_1'))).toBe(true);
    expect(isLtr(await screen.findByText('evt_1'))).toBe(true);
  });

  it('keeps staff emails left-to-right', async () => {
    const api = {
      listFlaggedVisits: vi.fn(async () => [
        { id: 'f1', partnerName: 'P', gymName: 'G', staffEmail: 'desk@example.test', seenAt: new Date().toISOString(), reason: 'expired' },
      ]),
    } as unknown as AdminApi;
    render(<Flagged api={api} />);

    expect(isLtr(await screen.findByText('desk@example.test'))).toBe(true);
  });

  it('keeps dates and times shown on their own left-to-right', async () => {
    const api = {
      listFlaggedVisits: vi.fn(async () => [
        { id: 'f1', partnerName: 'P', gymName: 'G', staffEmail: null, seenAt: '2026-12-10T20:30:00+00:00', reason: 'expired' },
      ]),
      listBillingStops: vi.fn(async () => [
        { subscriptionId: 'sub_1', queuedAt: '2026-12-10T20:05:00+00:00', stoppedAt: null, attempts: 0, lastError: null },
      ]),
      listPaymentEvents: vi.fn(async () => [
        { id: 'evt_1', type: 'invoice.paid', receivedAt: '2026-12-10T20:10:00+00:00' },
      ]),
    } as unknown as AdminApi;
    render(<Flagged api={api} />);
    render(<Billing api={api} />);

    expect(isLtr(await screen.findByText('11 Dec 2026, 00:30'))).toBe(true);
    expect(isLtr(await screen.findByText('11 Dec 2026, 00:05'))).toBe(true);
    expect(isLtr(await screen.findByText('11 Dec 2026, 00:10'))).toBe(true);
  });

  const partner: SettlementPartner = {
    partnerId: 'p1',
    legalName: 'Partner One',
    paidVisits: 1,
    netAmount: 10,
    settlementId: 's1',
    correctionsAmount: 0,
    payoutId: 'pay1',
    paidOn: '2026-12-05',
    reference: 'REF-2',
  };

  it('keeps a bank reference left-to-right, and its input box', () => {
    render(<PayoutCell partner={partner} onRecord={() => {}} onCancel={() => {}} />);
    expect(isLtr(screen.getByText('REF-2'))).toBe(true);
    cleanup();

    render(
      <PayoutCell partner={{ ...partner, payoutId: null, paidOn: null, reference: null }} onRecord={() => {}} onCancel={() => {}} />,
    );
    expect(screen.getByLabelText('Bank reference for Partner One').getAttribute('dir')).toBe('ltr');
  });
});
