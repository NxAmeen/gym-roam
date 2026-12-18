import { useState, type FormEvent } from 'react';

import type { SettlementPartner } from './api';
import { longDay, uaeDay } from './dates';
import { Field } from './Field';
import { Ltr } from './Ltr';

/** Whether one gym has been paid for the month, and the controls to change it. */
export function PayoutCell({
  partner,
  onRecord,
  onCancel,
}: {
  partner: SettlementPartner;
  onRecord: (settlementId: string, paidOn: string, reference: string) => void;
  onCancel: (payoutId: string, reason: string) => void;
}) {
  const [paidOn, setPaidOn] = useState(() => uaeDay(0));
  const [reference, setReference] = useState('');
  const [cancelling, setCancelling] = useState(false);
  const [reason, setReason] = useState('');
  const name = partner.legalName;
  const { payoutId } = partner;

  // Corrections can take a month to zero.
  if (!payoutId && partner.netAmount <= 0) return <span>Nothing to pay</span>;

  if (!payoutId) {
    const record = (event: FormEvent) => {
      event.preventDefault();
      onRecord(partner.settlementId, paidOn, reference.trim());
    };
    return (
      <>
        <span>Not paid yet</span>
        <form onSubmit={record}>
          <Field label={`Date paid to ${name}`} type="date" value={paidOn} onChange={setPaidOn} required />
          <Field
            label={`Bank reference for ${name}`}
            ltr
            value={reference}
            onChange={setReference}
            required
          />
          <button type="submit" aria-label={`Record payout to ${name}`}>
            Record payout
          </button>
        </form>
      </>
    );
  }

  const cancel = (event: FormEvent) => {
    event.preventDefault();
    onCancel(payoutId, reason.trim());
  };

  return (
    <>
      <span>
        {`Paid on ${longDay(partner.paidOn!)}, reference `}
        <Ltr>{partner.reference}</Ltr>
      </span>
      {!cancelling && (
        <button
          type="button"
          aria-label={`Cancel payout to ${name}`}
          onClick={() => setCancelling(true)}
        >
          Cancel payout
        </button>
      )}
      {cancelling && (
        <form onSubmit={cancel}>
          <Field
            label={`Reason for cancelling the payout to ${name}`}
            maxLength={200}
            value={reason}
            onChange={setReason}
            required
          />
          <button type="submit">Confirm cancel</button>
          <button type="button" onClick={() => setCancelling(false)}>
            Keep it
          </button>
        </form>
      )}
    </>
  );
}
