import { useEffect, useState } from 'react';

import type { AdminApi, OwnerCorrection, StatementLine } from './api';
import { longDay, monthName } from './dates';
import { Ltr } from './Ltr';
import { aed, signedAed } from './money';

/** What the platform owes for each approved month. Drafts are never sent. */
export function OwnerStatements({ api }: { api: AdminApi }) {
  const [data, setData] = useState<{ lines: StatementLine[]; corrections: OwnerCorrection[] }>();
  const [loadFailed, setLoadFailed] = useState(false);

  useEffect(() => {
    Promise.all([api.ownerStatements(), api.ownerCorrections()])
      .then(([lines, corrections]) => setData({ lines, corrections }))
      .catch(() => setLoadFailed(true));
  }, [api]);

  const entries = data ? [...data.lines, ...data.corrections] : [];
  // Newest first. A month can have corrections and no visits.
  const months = [...new Set(entries.map((entry) => entry.month))].sort().reverse();
  const severalBusinesses = new Set(entries.map((entry) => entry.partnerName)).size > 1;

  return (
    <section aria-label="Monthly statements">
      <h2>Monthly statements</h2>
      {loadFailed && <p role="alert">Could not load your statements.</p>}
      {!data && !loadFailed && <p>Loading…</p>}
      {data && months.length === 0 && <p>No approved months yet.</p>}
      {months.length > 0 && (
        <p>
          A month covers membership periods that ended in it, so some visits may be from the month
          before. It counts one paid visit per member, per branch, per UAE day.
        </p>
      )}
      {months.map((month) => {
        const rows = data!.lines.filter((line) => line.month === month);
        const fixes = data!.corrections.filter((fix) => fix.month === month);
        const all = [...rows, ...fixes];
        const sum = (list: { amount: number }[]) => list.reduce((total, x) => total + x.amount, 0);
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
                    <td>
                      <Ltr>{aed(line.amount)}</Ltr>
                    </td>
                  </tr>
                ))}
                {fixes.map((fix, index) => (
                  <tr key={index}>
                    <td>
                      {`Correction for ${monthName(fix.correctsMonth)}: ${fix.reason}`}
                      {severalBusinesses ? `, ${fix.partnerName}` : ''}
                    </td>
                    <td />
                    <td>
                      <Ltr>{signedAed(fix.amount)}</Ltr>
                    </td>
                  </tr>
                ))}
              </tbody>
              <tfoot>
                <tr>
                  <th scope="row">Total</th>
                  <td>{rows.reduce((sum, line) => sum + line.paidVisits, 0)}</td>
                  <td>
                    <Ltr>{aed(sum(all))}</Ltr>
                  </td>
                </tr>
              </tfoot>
            </table>
            <p>Gyms’ share: {`${all[0].sharePercent}%`}</p>
            {/* One payout per business, however many branches it has. */}
            {[...new Map(all.map((entry) => [entry.partnerName, entry])).values()].map((line) => {
              // Less than half a fils is zero, after adding up decimals.
              const owed = sum(all.filter((entry) => entry.partnerName === line.partnerName));
              const state = line.paidOn ? (
                <>
                  {`Paid on ${longDay(line.paidOn)}, reference `}
                  <Ltr>{line.reference}</Ltr>
                </>
              ) : owed < 0.005
                  ? 'Nothing to pay'
                  : 'Not paid yet';
              return (
                <p key={line.partnerName}>
                  {severalBusinesses && `${line.partnerName}: `}
                  {state}
                </p>
              );
            })}
          </div>
        );
      })}
    </section>
  );
}
