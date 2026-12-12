import { useEffect, useState } from 'react';

import type { AdminApi, StatementLine } from './api';
import { longDay } from './dates';
import { aed } from './money';

function monthName(month: string): string {
  return new Intl.DateTimeFormat('en-GB', {
    month: 'long',
    year: 'numeric',
    timeZone: 'UTC',
  }).format(new Date(month));
}

/** What the platform owes for each approved month. Drafts are never sent. */
export function OwnerStatements({ api }: { api: AdminApi }) {
  const [lines, setLines] = useState<StatementLine[]>();
  const [loadFailed, setLoadFailed] = useState(false);

  useEffect(() => {
    api
      .ownerStatements()
      .then(setLines)
      .catch(() => setLoadFailed(true));
  }, [api]);

  // The database returns the newest month first.
  const months = [...new Set(lines?.map((line) => line.month))];
  const severalBusinesses = new Set(lines?.map((line) => line.partnerName)).size > 1;

  return (
    <section aria-label="Monthly statements">
      <h2>Monthly statements</h2>
      {loadFailed && <p role="alert">Could not load your statements.</p>}
      {!lines && !loadFailed && <p>Loading…</p>}
      {lines?.length === 0 && <p>No approved months yet.</p>}
      {months.length > 0 && (
        <p>
          A month covers membership periods that ended in it, so some visits may be from the month
          before. It counts one paid visit per member, per branch, per UAE day.
        </p>
      )}
      {months.map((month) => {
        const rows = lines!.filter((line) => line.month === month);
        return (
          <div key={month}>
            <table>
              <caption>{monthName(month)}</caption>
              <thead>
                <tr>
                  <th>Branch</th>
                  <th>Paid visits</th>
                  <th>Amount</th>
                </tr>
              </thead>
              <tbody>
                {rows.map((line) => (
                  <tr key={line.locationId}>
                    <td>
                      {severalBusinesses
                        ? `${line.branchName}, ${line.partnerName}`
                        : line.branchName}
                    </td>
                    <td>{line.paidVisits}</td>
                    <td>{aed(line.amount)}</td>
                  </tr>
                ))}
              </tbody>
              <tfoot>
                <tr>
                  <th scope="row">Total</th>
                  <td>{rows.reduce((sum, line) => sum + line.paidVisits, 0)}</td>
                  <td>{aed(rows.reduce((sum, line) => sum + line.amount, 0))}</td>
                </tr>
              </tfoot>
            </table>
            <p>Gyms’ share: {`${rows[0].sharePercent}%`}</p>
            {/* One payout per business, however many branches it has. */}
            {[...new Map(rows.map((line) => [line.partnerName, line])).values()].map((line) => {
              const state = line.paidOn
                ? `Paid on ${longDay(line.paidOn)}, reference ${line.reference}`
                : 'Not paid yet';
              return (
                <p key={line.partnerName}>
                  {severalBusinesses ? `${line.partnerName}: ${state}` : state}
                </p>
              );
            })}
          </div>
        );
      })}
    </section>
  );
}
