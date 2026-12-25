import { useCallback, useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from 'react';

import type { AdminApi, Correction, Partner } from './api';
import { NoAnswer, noAnswerText } from './api';
import { monthName } from './dates';
import { Field } from './Field';
import { Ltr } from './Ltr';
import { signedAed } from './money';

function messageFor(error: unknown): string {
  if (error instanceof NoAnswer) return noAnswerText;
  const code = (error as { message?: string })?.message;
  if (code === 'month_not_approved') return 'Choose a month that is already approved.';
  if (code === 'invalid_amount')
    return 'Enter an amount other than zero, with at most two decimals.';
  if (code === 'invalid_reason') return 'Write a reason, up to 200 characters.';
  if (code === 'looks_like_iban') return 'That looks like an account number. Leave it out.';
  if (code === 'too_much') return 'That takes back more than the gym was owed for that month.';
  if (code === 'already_used')
    return 'An approved month has used it. Add a new correction instead.';
  if (code === 'already_withdrawn') return 'That correction is already withdrawn.';
  if (code === 'reason_required') return 'Give a reason for withdrawing.';
  return 'Something went wrong. Try again.';
}

function stateOf(correction: Correction): ReactNode {
  if (correction.withdrawn) return 'Withdrawn';
  if (correction.waiting === 0) return 'Used';
  if (correction.used === 0) return 'Waiting';
  return (
    <>
      Partly used, <Ltr>{signedAed(correction.waiting)}</Ltr> waiting
    </>
  );
}

function Row({
  correction,
  onWithdraw,
}: {
  correction: Correction;
  onWithdraw: (id: string, reason: string) => void;
}) {
  const [asking, setAsking] = useState(false);
  const [reason, setReason] = useState('');
  const what = `${correction.legalName}, ${monthName(correction.correctsMonth)}`;

  const withdraw = (event: FormEvent) => {
    event.preventDefault();
    onWithdraw(correction.id, reason.trim());
  };

  return (
    <li>
      <span>
        {`${what}: `}
        <Ltr>{signedAed(correction.amount)}</Ltr>
        {`. ${correction.reason}`}
      </span>
      <span className="status">{stateOf(correction)}</span>
      {/* Only while no approved month has used any of it. */}
      {!correction.withdrawn && correction.used === 0 && !asking && (
        <button
          type="button"
          aria-label={`Withdraw correction for ${what}`}
          onClick={() => setAsking(true)}
        >
          Withdraw
        </button>
      )}
      {asking && !correction.withdrawn && (
        <form onSubmit={withdraw}>
          <Field
            label="Reason for withdrawing"
            value={reason}
            onChange={setReason}
            required
            maxLength={200}
          />
          <button type="submit">Confirm withdraw</button>
          <button type="button" onClick={() => setAsking(false)}>
            Keep it
          </button>
        </form>
      )}
    </li>
  );
}

/** Fixes to approved months. The next month calculated picks them up. */
export function Corrections({
  api,
  refresh,
  onChange,
}: {
  api: AdminApi;
  /** A new value reloads the list, for example after a month is approved. */
  refresh: unknown;
  onChange: () => void;
}) {
  const [partners, setPartners] = useState<Partner[]>([]);
  const [list, setList] = useState<Correction[]>();
  const [loadFailed, setLoadFailed] = useState(false);
  const [problem, setProblem] = useState('');
  const [partnerId, setPartnerId] = useState('');
  const [month, setMonth] = useState('');
  const [amount, setAmount] = useState('');
  const [reason, setReason] = useState('');
  const partnerField = useId();

  const load = useCallback(async () => {
    try {
      const [gyms, corrections] = await Promise.all([api.listPartners(), api.listCorrections()]);
      setPartners(gyms);
      setList(corrections);
      setLoadFailed(false);
    } catch {
      setLoadFailed(true);
    }
  }, [api]);

  useEffect(() => {
    void load();
  }, [load, refresh]);

  // A second click while the first is still being saved would add it twice.
  const busy = useRef(false);

  // What was typed is kept when the database refuses it.
  const act = async (action: () => Promise<void>) => {
    if (busy.current) return false;
    busy.current = true;
    setProblem('');
    try {
      await action();
      await load();
      onChange();
      return true;
    } catch (error) {
      setProblem(messageFor(error));
      // Shows whether it was saved after all.
      if (error instanceof NoAnswer) await load();
      return false;
    } finally {
      busy.current = false;
    }
  };

  const add = async (event: FormEvent) => {
    event.preventDefault();
    const added = await act(() =>
      api.addCorrection(partnerId, `${month}-01`, Number(amount), reason.trim()),
    );
    if (added) {
      setAmount('');
      setReason('');
    }
  };

  return (
    <section aria-label="Corrections">
      <h2>Corrections</h2>
      <p>
        Fixes a mistake in an approved month. The approved month does not change: the amount joins
        the next month you calculate.
      </p>
      {loadFailed && <p role="alert">Could not load the corrections.</p>}
      {problem && <p role="alert">{problem}</p>}
      <form onSubmit={add}>
        <label htmlFor={partnerField}>Gym business</label>
        <select
          id={partnerField}
          value={partnerId}
          onChange={(event) => setPartnerId(event.target.value)}
          required
        >
          <option value="">Choose a business</option>
          {partners.map((partner) => (
            <option key={partner.id} value={partner.id}>
              {partner.legalName}
            </option>
          ))}
        </select>
        <Field
          label="Month that was wrong"
          type="month"
          value={month}
          onChange={setMonth}
          required
        />
        <Field
          label="Amount in AED (minus to take back)"
          type="number"
          step="0.01"
          value={amount}
          onChange={setAmount}
          required
        />
        <Field
          label="Reason (the gym reads this)"
          value={reason}
          onChange={setReason}
          required
        />
        <p>Never name a member or give their details in the reason.</p>
        <button type="submit">Add correction</button>
      </form>
      {list?.length === 0 && <p>No corrections yet.</p>}
      <ul>
        {list?.map((correction) => (
          <Row
            key={correction.id}
            correction={correction}
            onWithdraw={(id, why) => void act(() => api.withdrawCorrection(id, why))}
          />
        ))}
      </ul>
    </section>
  );
}
