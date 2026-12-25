import { useCallback, useEffect, useState } from 'react';

import type { AdminApi, BillingStop, PaymentEvent } from './api';
import { uaeDateTime } from './dates';
import { Ltr } from './Ltr';

// The runbook's rule: a cancellation still waiting after 2 hours needs a person.
const stuckAfterMs = 2 * 60 * 60 * 1000;

/** Still waiting after 2 hours. Used by the page and the menu count. */
export function isStuck(stop: BillingStop): boolean {
  return !stop.stoppedAt && Date.now() - new Date(stop.queuedAt).getTime() > stuckAfterMs;
}

type Loaded<T> = T[] | 'failed' | undefined;

function load<T>(fetch: () => Promise<T[]>, set: (value: Loaded<T>) => void) {
  fetch()
    .then(set)
    .catch(() => set('failed'));
}

function StopStatus({ stop }: { stop: BillingStop }) {
  if (stop.stoppedAt) return <td>{`Stopped ${uaeDateTime(stop.stoppedAt)}`}</td>;
  if (isStuck(stop)) return <td className="problem">Stuck. See runbook section 7</td>;
  return <td>Waiting</td>;
}

/** Cancellations for erased accounts and events from Stripe. View only. */
export function Billing({ api }: { api: AdminApi }) {
  const [stops, setStops] = useState<Loaded<BillingStop>>();
  const [events, setEvents] = useState<Loaded<PaymentEvent>>();

  const loadBoth = useCallback(() => {
    load(() => api.listBillingStops(), setStops);
    load(() => api.listPaymentEvents(), setEvents);
  }, [api]);

  useEffect(loadBoth, [loadBoth]);

  return (
    <section aria-label="Billing">
      <h2>Billing</h2>
      {(stops === 'failed' || events === 'failed') && (
        <button type="button" onClick={loadBoth}>
          Try again
        </button>
      )}

      <h3>Cancellations for deleted accounts</h3>
      <p>
        When a member's account is erased, their Stripe renewal is cancelled within the hour. One
        still waiting after 2 hours needs checking in Stripe (runbook section 7). Nothing here can be
        changed.
      </p>
      {stops === 'failed' ? (
        <p role="alert">Could not load cancellations.</p>
      ) : !stops ? (
        <p>Loading…</p>
      ) : stops.length === 0 ? (
        <p>No cancellations in the last 30 days.</p>
      ) : (
        <table>
          <thead>
            <tr>
              <th>Stripe subscription</th>
              <th>Queued (UAE)</th>
              <th>Status</th>
              <th>Attempts</th>
              <th>Last error</th>
            </tr>
          </thead>
          <tbody>
            {stops.map((stop) => (
              <tr key={stop.subscriptionId}>
                <td>
                  <Ltr>{stop.subscriptionId}</Ltr>
                </td>
                <td>
                  <Ltr>{uaeDateTime(stop.queuedAt)}</Ltr>
                </td>
                <StopStatus stop={stop} />
                <td>{stop.attempts}</td>
                <td>{stop.lastError ? <Ltr>{stop.lastError}</Ltr> : 'None'}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}

      <h3>Payment events from Stripe</h3>
      <p>The latest 100 events Stripe sent, newest first.</p>
      {events === 'failed' ? (
        <p role="alert">Could not load payment events.</p>
      ) : !events ? (
        <p>Loading…</p>
      ) : events.length === 0 ? (
        <p>No payment events yet.</p>
      ) : (
        <table>
          <thead>
            <tr>
              <th>Received (UAE)</th>
              <th>Type</th>
              <th>Event ID</th>
            </tr>
          </thead>
          <tbody>
            {events.map((event) => (
              <tr key={event.id}>
                <td>
                  <Ltr>{uaeDateTime(event.receivedAt)}</Ltr>
                </td>
                <td>
                  <Ltr>{event.type}</Ltr>
                </td>
                <td>
                  <Ltr>{event.id}</Ltr>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </section>
  );
}
