import { useCallback, useEffect, useId, useState, type FormEvent } from 'react';

import type { AdminApi, RecordReport } from './api';
import { uaeDate, uaeDateTime } from './dates';
import { Ltr } from './Ltr';

const outcomes = { fixed: 'Fixed', not_a_mistake: 'Not a mistake' } as const;
type Outcome = keyof typeof outcomes;

function messageFor(error: unknown): string {
  const code = (error as { message?: string })?.message;
  if (code === 'already_resolved') return 'Someone already answered this report. Reload the page.';
  if (code === 'reply_too_long') return 'Keep the reply to 500 characters.';
  return 'Something went wrong. Try again.';
}

function what(report: RecordReport): string {
  if (report.kind === 'visit') return `Visit: ${report.gymName}, ${report.emirate}`;
  return `Membership: ${report.planName ?? 'Membership'}`;
}

function when(report: RecordReport): string | null {
  if (report.kind === 'visit') return report.checkedInAt ? uaeDateTime(report.checkedInAt) : null;
  if (!report.periodStart || !report.periodEnd) return null;
  return `${uaeDate(report.periodStart)} to ${uaeDate(report.periodEnd)}`;
}

function Answer({
  report,
  onAnswer,
}: {
  report: RecordReport;
  onAnswer: (outcome: Outcome, reply: string) => Promise<void>;
}) {
  const id = useId();
  const [outcome, setOutcome] = useState<Outcome>();
  const [reply, setReply] = useState('');
  const [message, setMessage] = useState<string>();
  const [saving, setSaving] = useState(false);

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    const text = reply.trim();
    if (!outcome || !text) {
      setMessage('Choose Fixed or Not a mistake, and write a reply.');
      return;
    }
    setMessage(undefined);
    setSaving(true);
    try {
      await onAnswer(outcome, text);
    } catch (error) {
      setMessage(messageFor(error));
      setSaving(false);
    }
  };

  return (
    <form onSubmit={submit} aria-label={`Answer the report from ${report.memberEmail ?? 'a member'}`}>
      <fieldset>
        <legend>Outcome</legend>
        {(Object.keys(outcomes) as Outcome[]).map((key) => (
          <label key={key}>
            <input
              type="radio"
              name={`${id}-outcome`}
              value={key}
              checked={outcome === key}
              onChange={() => setOutcome(key)}
            />
            {outcomes[key]}
          </label>
        ))}
      </fieldset>
      <label htmlFor={`${id}-reply`}>Reply to the member</label>
      <textarea
        id={`${id}-reply`}
        value={reply}
        maxLength={500}
        rows={3}
        onChange={(event) => setReply(event.target.value)}
      />
      {message && <p role="alert">{message}</p>}
      <button type="submit" disabled={saving}>
        Send answer
      </button>
    </form>
  );
}

/** Members' reports that a visit or membership is wrong. Answering changes no record. */
export function RecordReports({ api }: { api: AdminApi }) {
  const [reports, setReports] = useState<RecordReport[]>();
  const [failed, setFailed] = useState(false);

  const load = useCallback(() => {
    api
      .listRecordReports()
      .then((rows) => {
        setReports(rows);
        setFailed(false);
      })
      .catch(() => setFailed(true));
  }, [api]);

  useEffect(load, [load]);

  if (failed) {
    return (
      <>
        <p role="alert">Could not load record reports.</p>
        <button type="button" onClick={load}>
          Try again
        </button>
      </>
    );
  }
  if (!reports) return <p>Loading…</p>;

  return (
    <section aria-label="Record reports">
      <h2>Record reports</h2>
      <p>
        Members who think one of their visits or memberships is wrong. Answering does not change
        the record. To fix what a gym was paid, add a correction under Settlements.
      </p>
      {reports.length === 0 ? (
        <p>No reports.</p>
      ) : (
        <ul>
          {reports.map((report) => {
            const moment = when(report);
            return (
              <li key={report.id}>
                <p>{report.memberEmail ? <Ltr>{report.memberEmail}</Ltr> : 'No email'}</p>
                <p>{what(report)}</p>
                {moment && (
                  <p>
                    <Ltr>{moment}</Ltr>
                  </p>
                )}
                <blockquote>{report.note}</blockquote>
                {report.status === 'open' ? (
                  <>
                    <p>Waiting for an answer</p>
                    <Answer
                      report={report}
                      onAnswer={async (outcome, reply) => {
                        await api.resolveRecordReport(report.id, outcome, reply);
                        load();
                      }}
                    />
                  </>
                ) : (
                  <p>{`${outcomes[report.status]}: ${report.reply}`}</p>
                )}
              </li>
            );
          })}
        </ul>
      )}
    </section>
  );
}
