import { useCallback, useEffect, useId, useRef, useState, type FormEvent } from 'react';

import type { AdminApi, Program, Workout } from './api';
import { NoAnswer, noAnswerText } from './api';
import { Field } from './Field';

// Limits the database also checks.
const maxWeeks = 12;
const maxPerWeek = 7;

// Each week is a list of chosen workout ids. An empty string is a place not chosen yet.
type Weeks = string[][];

const emptyForm = {
  title: '',
  level: 'beginner' as Program['level'],
  source: 'own' as Program['source'],
};

function messageFor(error: unknown): string {
  if (error instanceof NoAnswer) return noAnswerText;
  const code = (error as { message?: string })?.message;
  if (code === 'name_required') return 'Add a title.';
  if (code === 'weeks_required') {
    return 'A program needs 1 to 12 weeks, each with 1 to 7 workouts.';
  }
  if (code === 'workout_not_found') return 'One of the workouts no longer exists. Choose again.';
  if (code === 'workouts_not_approved') return 'Approve every workout in this program first.';
  return 'Something went wrong. Try again.';
}

const weekWord = (weeks: number) => `${weeks} ${weeks === 1 ? 'week' : 'weeks'}`;

export function Programs({ api }: { api: AdminApi }) {
  const [programs, setPrograms] = useState<Program[]>();
  const [workouts, setWorkouts] = useState<Workout[]>();
  const [loadFailed, setLoadFailed] = useState(false);
  const [problem, setProblem] = useState('');
  const [form, setForm] = useState(emptyForm);
  const [weeks, setWeeks] = useState<Weeks>([['']]);
  // The program being edited. Without one, the form adds a new program.
  const [editingId, setEditingId] = useState<string>();
  const formRef = useRef<HTMLFormElement>(null);
  const levelId = useId();
  const sourceId = useId();

  const load = useCallback(async () => {
    try {
      const [programList, workoutList] = await Promise.all([
        api.listPrograms(),
        api.listWorkouts(),
      ]);
      setPrograms(programList);
      setWorkouts(workoutList);
      setLoadFailed(false);
    } catch {
      setLoadFailed(true);
    }
  }, [api]);

  useEffect(() => {
    void load();
  }, [load]);

  // Every change reloads, so the page shows what the database actually holds.
  // A second click while the first is still being saved would save it twice.
  const busy = useRef(false);
  const run = async (action: () => Promise<void>) => {
    if (busy.current) return false;
    busy.current = true;
    setProblem('');
    try {
      await action();
      await load();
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

  if (loadFailed) {
    return (
      <>
        <p role="alert">Could not load the programs.</p>
        <button type="button" onClick={load}>
          Try again
        </button>
      </>
    );
  }
  if (!programs || !workouts) return <p>Loading…</p>;

  const choose = (week: number, place: number) => (id: string) =>
    setWeeks(weeks.map((w, i) => (i === week ? w.map((x, j) => (j === place ? id : x)) : w)));
  const addPlace = (week: number) =>
    setWeeks(weeks.map((w, i) => (i === week ? [...w, ''] : w)));
  const removePlace = (week: number, place: number) =>
    setWeeks(weeks.map((w, i) => (i === week ? w.filter((_, j) => j !== place) : w)));

  const clear = () => {
    setForm(emptyForm);
    setWeeks([['']]);
    setEditingId(undefined);
  };

  const edit = (program: Program) => {
    setProblem('');
    setEditingId(program.id);
    setForm({ title: program.title, level: program.level, source: program.source });
    const byWeek: Weeks = Array.from({ length: program.weeks }, () => []);
    for (const slot of program.workouts) byWeek[slot.week - 1].push(slot.workoutId);
    setWeeks(byWeek);
    // The form is above the list, so bring it into view.
    formRef.current?.scrollIntoView?.();
  };

  const save = async (event: FormEvent) => {
    event.preventDefault();
    if (weeks.some((week) => week.some((id) => id === ''))) {
      setProblem('Choose a workout in every place.');
      return;
    }
    const program = { ...form, weeks };
    const saved = await run(() =>
      editingId ? api.updateProgram(editingId, program) : api.addProgram(program),
    );
    if (saved) clear();
  };

  return (
    <>
      {problem && (
        <p role="alert" className="problem">
          {problem}
        </p>
      )}
      <form onSubmit={save} ref={formRef}>
        {editingId && (
          <p>Saving sends this program back to pending until you approve it again.</p>
        )}
        <Field
          label="Title"
          maxLength={100}
          value={form.title}
          onChange={(title) => setForm({ ...form, title })}
          required
        />
        <label htmlFor={levelId}>Level</label>
        <select
          id={levelId}
          value={form.level}
          onChange={(event) =>
            setForm({ ...form, level: event.target.value as Program['level'] })
          }
        >
          <option value="beginner">beginner</option>
          <option value="intermediate">intermediate</option>
          <option value="advanced">advanced</option>
        </select>
        <label htmlFor={sourceId}>Source</label>
        <select
          id={sourceId}
          value={form.source}
          onChange={(event) =>
            setForm({ ...form, source: event.target.value as Program['source'] })
          }
        >
          <option value="own">own</option>
          <option value="licensed">licensed</option>
          <option value="trainer">trainer</option>
        </select>
        {form.source === 'licensed' && <p>Licensed content needs a written licence on file.</p>}

        {weeks.map((week, w) => (
          <fieldset key={w}>
            <legend>Week {w + 1}</legend>
            {week.map((id, p) => (
              <WorkoutChoice
                key={p}
                label={`Week ${w + 1} workout ${p + 1}`}
                value={id}
                workouts={workouts}
                onChange={choose(w, p)}
                onRemove={week.length > 1 ? () => removePlace(w, p) : undefined}
              />
            ))}
            {week.length < maxPerWeek && (
              <button type="button" onClick={() => addPlace(w)}>
                Add workout to week {w + 1}
              </button>
            )}
            {weeks.length > 1 && (
              <button type="button" onClick={() => setWeeks(weeks.filter((_, i) => i !== w))}>
                Remove week {w + 1}
              </button>
            )}
          </fieldset>
        ))}
        {weeks.length < maxWeeks && (
          <button type="button" onClick={() => setWeeks([...weeks, ['']])}>
            Add week
          </button>
        )}
        <button type="submit">{editingId ? 'Save changes' : 'Save program'}</button>
        {editingId && (
          <button
            type="button"
            onClick={() => {
              setProblem('');
              clear();
            }}
          >
            Cancel
          </button>
        )}
      </form>

      {programs.length === 0 && <p>No programs yet.</p>}
      {programs.map((program) => {
        const approved = program.status === 'approved';
        const verb = approved ? 'Hide' : 'Approve';
        const weekNumbers = Array.from({ length: program.weeks }, (_, i) => i + 1);
        return (
          <section key={program.id} aria-label={program.title}>
            <h2>
              {program.title} <span className="status">{program.status}</span>
            </h2>
            <p>{`${program.level}, ${weekWord(program.weeks)}, ${program.source}`}</p>
            {program.waitingOn.length > 0 && (
              <p className="problem">
                {`Waiting on: ${program.waitingOn.join(', ')}. Approve those workouts first.`}
              </p>
            )}
            {weekNumbers.map((week) => (
              <div key={week}>
                <h3>Week {week}</h3>
                <ol>
                  {program.workouts
                    .filter((slot) => slot.week === week)
                    .map((slot) => (
                      <li key={slot.position}>{slot.title}</li>
                    ))}
                </ol>
              </div>
            ))}
            <button
              type="button"
              aria-label={`${verb} ${program.title}`}
              onClick={() =>
                run(() => api.setProgramStatus(program.id, approved ? 'hidden' : 'approved'))
              }
            >
              {verb}
            </button>
            <button type="button" aria-label={`Edit ${program.title}`} onClick={() => edit(program)}>
              Edit
            </button>
          </section>
        );
      })}
    </>
  );
}

function WorkoutChoice({
  label,
  value,
  workouts,
  onChange,
  onRemove,
}: {
  label: string;
  value: string;
  workouts: Workout[];
  onChange: (id: string) => void;
  onRemove?: () => void;
}) {
  const id = useId();
  return (
    <>
      <label htmlFor={id}>{label}</label>
      <select id={id} value={value} onChange={(event) => onChange(event.target.value)}>
        <option value="">Choose a workout</option>
        {workouts.map((workout) => (
          <option key={workout.id} value={workout.id}>
            {workout.status === 'approved' ? workout.title : `${workout.title} (${workout.status})`}
          </option>
        ))}
      </select>
      {onRemove && (
        <button type="button" onClick={onRemove}>
          Remove {label.toLowerCase()}
        </button>
      )}
    </>
  );
}
