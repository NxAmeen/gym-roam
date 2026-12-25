import { useCallback, useEffect, useState, type FormEvent } from 'react';

import type { AdminApi, OwnerLocation, VisitCount } from './api';
import { uaeDay } from './dates';
import { Field } from './Field';
import { Ltr } from './Ltr';
import { OwnerStatements } from './OwnerStatements';

const rangeProblem = 'Choose an end date after the start, at most 92 days apart.';

function uaeTime(moment: string): string {
  return new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Asia/Dubai',
    hour: '2-digit',
    minute: '2-digit',
  }).format(new Date(moment));
}

/** Every day from start to end, as YYYY-MM-DD. */
function daysBetween(start: string, end: string): string[] {
  const days: string[] = [];
  for (let at = Date.parse(start); at <= Date.parse(end); at += 86_400_000) {
    days.push(new Date(at).toISOString().slice(0, 10));
  }
  return days;
}

const visitWord = (visits: number) => `${visits} ${visits === 1 ? 'visit' : 'visits'}`;

/** Visits per day as bars. The table below is the readable version. */
function VisitChart({ counts, days }: { counts: VisitCount[]; days: string[] }) {
  const perDay = new Map<string, number>();
  for (const count of counts) perDay.set(count.day, (perDay.get(count.day) ?? 0) + count.visits);
  const most = Math.max(1, ...perDay.values());
  return (
    <div className="chart" aria-hidden="true">
      {days.map((day) => (
        <span
          key={day}
          className="bar"
          title={`${day}: ${visitWord(perDay.get(day) ?? 0)}`}
          style={{ height: `${Math.round(((perDay.get(day) ?? 0) / most) * 100)}%` }}
        />
      ))}
    </div>
  );
}

export function Owner({ api }: { api: AdminApi }) {
  const [branches, setBranches] = useState<OwnerLocation[]>();
  const [loadFailed, setLoadFailed] = useState(false);
  const [from, setFrom] = useState(() => uaeDay(29));
  const [to, setTo] = useState(() => uaeDay(0));
  const [counts, setCounts] = useState<VisitCount[]>();
  const [shown, setShown] = useState<{ from: string; to: string }>();
  const [problem, setProblem] = useState('');
  const [times, setTimes] = useState<{ title: string; list: string }>();

  const show = useCallback(
    async (start: string, end: string) => {
      setProblem('');
      setTimes(undefined);
      setCounts(undefined);
      try {
        setCounts(await api.visitCounts(start, end));
        setShown({ from: start, to: end });
      } catch (error) {
        const code = (error as { message?: string })?.message;
        setProblem(code === 'bad_range' ? rangeProblem : 'Could not load the visits.');
      }
    },
    [api],
  );

  const loadBranches = useCallback(
    () =>
      api
        .ownerLocations()
        .then((loaded) => {
          setBranches(loaded);
          setLoadFailed(false);
        })
        .catch(() => setLoadFailed(true)),
    [api],
  );

  useEffect(() => {
    void loadBranches();
    void show(uaeDay(29), uaeDay(0));
  }, [loadBranches, show]);

  if (loadFailed) {
    const again = () => {
      void loadBranches();
      void show(from, to);
    };
    return (
      <>
        <p role="alert">Could not load your branches.</p>
        <button type="button" onClick={again}>
          Try again
        </button>
      </>
    );
  }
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
            {shown && <VisitChart counts={counts} days={daysBetween(shown.from, shown.to)} />}
            <ul aria-label="Visits per branch" className="totals">
              {branches
                .map((branch) => ({
                  branch,
                  visits: counts
                    .filter((count) => count.locationId === branch.id)
                    .reduce((sum, count) => sum + count.visits, 0),
                }))
                .filter(({ visits }) => visits > 0)
                .map(({ branch, visits }) => (
                  <li key={branch.id}>
                    <span>{branch.name}</span>
                    <strong>{visitWord(visits)}</strong>
                  </li>
                ))}
            </ul>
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
                    <td>
                      <Ltr>{count.day}</Ltr>
                    </td>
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
            <p>
              <Ltr>{times.list}</Ltr>
            </p>
          </>
        )}
      </section>

      <OwnerStatements api={api} />
    </>
  );
}
