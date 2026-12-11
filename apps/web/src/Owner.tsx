import { useCallback, useEffect, useState, type FormEvent } from 'react';

import type { AdminApi, OwnerLocation, VisitCount } from './api';
import { Field } from './Field';
import { OwnerStatements } from './OwnerStatements';

const rangeProblem = 'Choose an end date after the start, at most 92 days apart.';

// The date in the UAE, as YYYY-MM-DD, some days ago.
function uaeDay(daysAgo: number): string {
  const moment = new Date(Date.now() - daysAgo * 86_400_000);
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Dubai' }).format(moment);
}

function uaeTime(moment: string): string {
  return new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Asia/Dubai',
    hour: '2-digit',
    minute: '2-digit',
  }).format(new Date(moment));
}

export function Owner({ api }: { api: AdminApi }) {
  const [branches, setBranches] = useState<OwnerLocation[]>();
  const [loadFailed, setLoadFailed] = useState(false);
  const [from, setFrom] = useState(() => uaeDay(29));
  const [to, setTo] = useState(() => uaeDay(0));
  const [counts, setCounts] = useState<VisitCount[]>();
  const [problem, setProblem] = useState('');
  const [times, setTimes] = useState<{ title: string; list: string }>();

  const show = useCallback(
    async (start: string, end: string) => {
      setProblem('');
      setTimes(undefined);
      setCounts(undefined);
      try {
        setCounts(await api.visitCounts(start, end));
      } catch (error) {
        const code = (error as { message?: string })?.message;
        setProblem(code === 'bad_range' ? rangeProblem : 'Could not load the visits.');
      }
    },
    [api],
  );

  useEffect(() => {
    api
      .ownerLocations()
      .then(setBranches)
      .catch(() => setLoadFailed(true));
    void show(uaeDay(29), uaeDay(0));
  }, [api, show]);

  if (loadFailed) return <p role="alert">Could not load your branches.</p>;
  if (!branches) return <p>Loading…</p>;

  const nameOf = (id: string) => branches.find((branch) => branch.id === id)?.name ?? '';

  const showTimes = async (count: VisitCount) => {
    setProblem('');
    const title = `${nameOf(count.locationId)}, ${count.day}`;
    try {
      const list = await api.visitTimes(count.locationId, count.day);
      setTimes({ title, list: list.map(uaeTime).join(', ') });
    } catch {
      setProblem('Could not load the visit times.');
    }
  };

  const submit = (event: FormEvent) => {
    event.preventDefault();
    void show(from, to);
  };

  return (
    <>
      <section aria-label="Your branches">
        <h2>Your branches</h2>
        <ul>
          {branches.map((branch) => (
            <li key={branch.id}>
              <strong>{branch.name}</strong>
              <span>{`${branch.partnerName}, ${branch.emirate}, ${branch.address}`}</span>
              <span className="status">{branch.status}</span>
            </li>
          ))}
        </ul>
      </section>

      <section aria-label="Visits">
        <h2>Visits</h2>
        <form onSubmit={submit}>
          <Field label="From" type="date" value={from} onChange={setFrom} required />
          <Field label="To" type="date" value={to} onChange={setTo} required />
          <button type="submit">Show visits</button>
        </form>
        {problem && <p role="alert">{problem}</p>}
        {counts?.length === 0 && <p>No visits in these dates.</p>}
        {counts && counts.length > 0 && (
          <>
            <p>Total visits: {counts.reduce((sum, count) => sum + count.visits, 0)}</p>
            <table>
              <thead>
                <tr>
                  <th>Day</th>
                  <th>Branch</th>
                  <th>Visits</th>
                  <th>Times</th>
                </tr>
              </thead>
              <tbody>
                {counts.map((count) => (
                  <tr key={`${count.locationId} ${count.day}`}>
                    <td>{count.day}</td>
                    <td>{nameOf(count.locationId)}</td>
                    <td>{count.visits}</td>
                    <td>
                      <button
                        type="button"
                        aria-label={`Times for ${nameOf(count.locationId)} on ${count.day}`}
                        onClick={() => showTimes(count)}
                      >
                        Show
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </>
        )}
        {times && (
          <>
            <h3>Visit times: {times.title}</h3>
            <p>{times.list}</p>
          </>
        )}
      </section>

      <OwnerStatements api={api} />
    </>
  );
}
