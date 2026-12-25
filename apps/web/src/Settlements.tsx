import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react';

import type { AdminApi, SettlementPartner, SettlementRun } from './api';
import { NoAnswer, noAnswerText } from './api';
import { Corrections } from './Corrections';
import { Field } from './Field';
import { PayoutCell } from './PayoutCell';
import { Ltr } from './Ltr';
import { aed, signedAed } from './money';

// The month before this one on the UAE clock, as "2026-01".
function lastMonth(): string {
  const [year, month] = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Dubai',
    year: 'numeric',
    month: '2-digit',
  })
    .format(new Date())
    .split('-')
    .map(Number);
  const previous = new Date(Date.UTC(year, month - 2, 1));
  return previous.toISOString().slice(0, 7);
}

function messageFor(error: unknown): string {
  if (error instanceof NoAnswer) return noAnswerText;
  const code = (error as { message?: string })?.message;
  if (code === 'share_not_set') return 'Set the gyms’ share first.';
  if (code === 'month_not_over')
    return 'A month can be calculated 24 hours after it ends, so late offline visits are included.';
  if (code === 'already_approved') return 'That month is already approved.';
  if (code === 'invalid_share') return 'The share must be more than 0 and at most 100.';
  if (code === 'invalid_date') return 'Choose a date from the approval day up to today.';
  if (code === 'invalid_reference') return 'Enter the bank reference, up to 100 characters.';
  if (code === 'looks_like_iban')
    return 'That looks like an account number. Enter the transfer reference instead.';
  if (code === 'already_paid') return 'That month is already recorded as paid.';
  if (code === 'already_cancelled') return 'That payout is already cancelled.';
  if (code === 'nothing_to_pay') return 'There is nothing to pay this gym.';
  if (code === 'reason_required') return 'Give a reason for cancelling.';
  if (code === 'invalid_reason') return 'Write a reason, up to 200 characters.';
  if (code === 'calculate_again') return 'Corrections changed. Calculate again before approving.';
  return 'Something went wrong. Try again.';
}

type Result = { run: SettlementRun | null; partners: SettlementPartner[] };

/** Monthly amounts owed to gym businesses. Nothing here moves money. */
export function Settlements({ api }: { api: AdminApi }) {
  const [month, setMonth] = useState(lastMonth);
  const [share, setShare] = useState('');
  const [result, setResult] = useState<Result>();
  const [loadFailed, setLoadFailed] = useState(false);
  const [problem, setProblem] = useState('');
  const [confirming, setConfirming] = useState(false);
  // Only the answer to the latest request is shown.
  const latest = useRef(0);

  const load = useCallback(async () => {
    const request = ++latest.current;
    setResult(undefined);
    setConfirming(false);
    setLoadFailed(false);
    if (!month) return;
    try {
      const run = await api.settlementRun(`${month}-01`);
      const partners = run ? await api.settlementPartners(run.id) : [];
      if (request === latest.current) setResult({ run, partners });
    } catch {
      if (request === latest.current) setLoadFailed(true);
    }
  }, [api, month]);

  useEffect(() => {
    void load();
  }, [load]);

  useEffect(() => {
    api
      .gymShare()
      // Only fills an empty field: never wipe what the administrator already typed.
      .then((percent) => setShare((typed) => typed || (percent === null ? '' : String(percent))))
      .catch(() => setProblem('Could not load the gyms’ share.'));
  }, [api]);

  // Every change reloads, so the page shows what the database actually holds.
  const act = async (action: () => Promise<void>, reload = true) => {
    setProblem('');
    try {
      await action();
    } catch (error) {
      setProblem(messageFor(error));
    }
    if (reload) await load();
  };

  const saveShare = (event: FormEvent) => {
    event.preventDefault();
    void act(() => api.setGymShare(Number(share)), false);
  };

  // A refused payout keeps what was typed. Reload only if the page is out of date.
  const payout = async (action: () => Promise<void>) => {
    setProblem('');
    try {
      await action();
    } catch (error) {
      setProblem(messageFor(error));
      const code = (error as { message?: string })?.message;
      const outOfDate = code === 'already_paid' || code === 'already_cancelled';
      if (!outOfDate && !(error instanceof NoAnswer)) return;
    }
    await load();
  };

  const run = result?.run;
  const approved = run?.status === 'approved';
  const stale = run?.needsRecalculation === true && !approved;
  const corrected = result?.partners.some((partner) => partner.correctionsAmount !== 0);

  return (
    <>
      {problem && (
        <p role="alert" className="problem">
          {problem}
        </p>
      )}
      <form onSubmit={saveShare}>
        <Field label="Gyms’ share (%)" type="number" value={share} onChange={setShare} required />
        <button type="submit">Save share</button>
      </form>

      <section aria-label="Settlement">
        <Field label="Month" type="month" value={month} onChange={setMonth} />
        {loadFailed && <p role="alert">Could not load this month.</p>}
        {result && !run && <p>Not calculated yet.</p>}
        {run && (
          <>
            <p>{`${approved ? 'Approved and locked' : 'Draft'}, calculated at ${run.sharePercent}% to gyms.`}</p>
            <p>{`Membership periods: ${run.periods} (${run.periodsWithoutVisits} with no visits)`}</p>
            <p>
              Collected: <Ltr>{aed(run.collected)}</Ltr>
            </p>
            <p>
              To gyms: <Ltr>{aed(run.gymsTotal)}</Ltr>
            </p>
            {run.correctionsTotal !== 0 && (
              <p>
                Corrections: <Ltr>{signedAed(run.correctionsTotal)}</Ltr>
              </p>
            )}
            <p>
              Kept by the platform: <Ltr>{aed(run.platformKept)}</Ltr>
            </p>
            {stale && <p role="alert">Corrections changed. Calculate again before approving.</p>}
            {run.periodsWithoutPrice > 0 && (
              <p role="alert">
                {`${run.periodsWithoutPrice} periods have no price recorded, so they pay gyms nothing.`}
              </p>
            )}
            {result.partners.length > 0 && (
              <table>
                <thead>
                  <tr>
                    <th>Gym business</th>
                    <th>Paid visits</th>
                    {corrected && <th>Corrections</th>}
                    <th>Owed</th>
                    {approved && <th>Payout</th>}
                  </tr>
                </thead>
                <tbody>
                  {result.partners.map((partner) => (
                    <tr key={partner.partnerId}>
                      <td>{partner.legalName}</td>
                      <td>{partner.paidVisits}</td>
                      {corrected && (
                        <td>
                          {partner.correctionsAmount === 0
                            ? ''
                            : <Ltr>{signedAed(partner.correctionsAmount)}</Ltr>}
                        </td>
                      )}
                      <td>
                        <Ltr>{aed(partner.netAmount)}</Ltr>
                      </td>
                      {approved && (
                        <td className="payout">
                          <PayoutCell
                            key={partner.payoutId ?? partner.settlementId}
                            partner={partner}
                            onRecord={(settlementId, paidOn, reference) =>
                              void payout(() => api.recordPayout(settlementId, paidOn, reference))
                            }
                            onCancel={(payoutId, reason) =>
                              void payout(() => api.cancelPayout(payoutId, reason))
                            }
                          />
                        </td>
                      )}
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </>
        )}
        {result && !approved && (
          <button type="button" onClick={() => act(() => api.calculateSettlement(`${month}-01`))}>
            {run ? 'Calculate again' : 'Calculate'}
          </button>
        )}
        {run && !approved && !stale && !confirming && (
          <button type="button" onClick={() => setConfirming(true)}>
            Approve
          </button>
        )}
        {run && !approved && !stale && confirming && (
          <>
            <p>An approved month cannot be changed.</p>
            <button type="button" onClick={() => act(() => api.approveSettlement(run.id))}>
              Yes, lock this month
            </button>
            <button type="button" onClick={() => setConfirming(false)}>
              Cancel
            </button>
          </>
        )}
      </section>

      {/* A change marks the draft as out of date, so the month is reloaded. */}
      <Corrections api={api} refresh={run?.status} onChange={() => void load()} />
    </>
  );
}
