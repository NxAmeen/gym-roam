import { useEffect, useState } from 'react';

import type { AdminApi, FlaggedVisit } from './api';

const reasons: Record<string, string> = {
  invalid_code: 'Code not recognised',
  expired: 'Code had expired',
  already_used: 'Code already used',
  too_old: 'Sent more than 24 hours late',
  no_active_subscription: 'No active membership',
  own_code: "Staff member's own code",
  location_unavailable: 'Gym could not admit members',
  staff_removed: 'Staff member removed',
};

// For example "11 Dec 2026, 00:30", on the UAE clock.
function uaeDateTime(moment: string): string {
  return new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Asia/Dubai',
    day: 'numeric',
    month: 'short',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  }).format(new Date(moment));
}

/** Offline check-ins that failed the server's check. */
export function Flagged({ api }: { api: AdminApi }) {
  const [visits, setVisits] = useState<FlaggedVisit[]>();
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    api
      .listFlaggedVisits()
      .then(setVisits)
      .catch(() => setFailed(true));
  }, [api]);

  if (failed) return <p role="alert">Could not load flagged visits.</p>;
  if (!visits) return <p>Loading…</p>;

  return (
    <section aria-label="Flagged visits">
      <h2>Flagged visits</h2>
      <p>
        Members let in while the desk was offline, where the check failed afterwards. These are not
        counted as visits.
      </p>
      {visits.length === 0 ? (
        <p>No flagged visits.</p>
      ) : (
        <table>
          <thead>
            <tr>
              <th>When (UAE)</th>
              <th>Gym</th>
              <th>Staff</th>
              <th>Reason</th>
            </tr>
          </thead>
          <tbody>
            {visits.map((visit) => (
              <tr key={visit.id}>
                <td>{uaeDateTime(visit.seenAt)}</td>
                <td>{`${visit.gymName}, ${visit.partnerName}`}</td>
                <td>{visit.staffEmail ?? 'Account removed'}</td>
                <td>{reasons[visit.reason] ?? visit.reason}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </section>
  );
}
