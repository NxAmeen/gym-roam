import { useCallback, useEffect, useId, useRef, useState, type FormEvent } from 'react';

import type { AdminApi, Workout } from './api';
import { NoAnswer, noAnswerText } from './api';
import { Field } from './Field';

// The exercise inputs hold text until the form is sent.
type Row = { name: string; sets: string; reps: string };

const emptyRow: Row = { name: '', sets: '3', reps: '' };

const emptyForm = {
  title: '',
  level: 'beginner' as Workout['level'],
  minutes: '',
  category: '',
  source: 'own' as Workout['source'],
};

function messageFor(error: unknown): string {
  if (error instanceof NoAnswer) return noAnswerText;
  const code = (error as { message?: string })?.message;
  if (code === 'name_required') return 'Add a title and a category.';
  if (code === 'exercises_required') {
    return 'Add at least one exercise, each with a name and reps.';
  }
  return 'Something went wrong. Check the numbers and try again.';
}

export function Workouts({ api }: { api: AdminApi }) {
  const [workouts, setWorkouts] = useState<Workout[]>();
  const [loadFailed, setLoadFailed] = useState(false);
  const [problem, setProblem] = useState('');
  const [form, setForm] = useState(emptyForm);
  const [rows, setRows] = useState<Row[]>([emptyRow]);
  // The workout being edited. Without one, the form adds a new workout.
  const [editingId, setEditingId] = useState<string>();
  const formRef = useRef<HTMLFormElement>(null);
  const levelId = useId();
  const sourceId = useId();

  const load = useCallback(async () => {
    try {
      setWorkouts(await api.listWorkouts());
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
        <p role="alert">Could not load the workouts.</p>
        <button type="button" onClick={load}>
          Try again
        </button>
      </>
    );
  }
  if (!workouts) return <p>Loading…</p>;

  const setRow = (index: number, key: keyof Row) => (value: string) =>
    setRows(rows.map((row, i) => (i === index ? { ...row, [key]: value } : row)));

  const clear = () => {
    setForm(emptyForm);
    setRows([emptyRow]);
    setEditingId(undefined);
  };

  const edit = (workout: Workout) => {
    setProblem('');
    setEditingId(workout.id);
    setForm({
      title: workout.title,
      level: workout.level,
      minutes: String(workout.durationMin),
      category: workout.category,
      source: workout.source,
    });
    setRows(workout.exercises.map((exercise) => ({ ...exercise, sets: String(exercise.sets) })));
    // The form is above the list, so bring it into view.
    formRef.current?.scrollIntoView?.();
  };

  const save = async (event: FormEvent) => {
    event.preventDefault();
    const workout = {
      title: form.title,
      level: form.level,
      durationMin: Number(form.minutes),
      category: form.category,
      source: form.source,
      exercises: rows.map((row) => ({ ...row, sets: Number(row.sets) })),
    };
    const saved = await run(() =>
      editingId ? api.updateWorkout(editingId, workout) : api.addWorkout(workout),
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
          <p>Saving sends this workout back to pending until you approve it again.</p>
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
            setForm({ ...form, level: event.target.value as Workout['level'] })
          }
        >
          <option value="beginner">beginner</option>
          <option value="intermediate">intermediate</option>
          <option value="advanced">advanced</option>
        </select>
        <Field
          label="Minutes"
          type="number"
          value={form.minutes}
          onChange={(minutes) => setForm({ ...form, minutes })}
          required
        />
        <Field
          label="Category"
          maxLength={50}
          value={form.category}
          onChange={(category) => setForm({ ...form, category })}
          required
        />
        <label htmlFor={sourceId}>Source</label>
        <select
          id={sourceId}
          value={form.source}
          onChange={(event) =>
            setForm({ ...form, source: event.target.value as Workout['source'] })
          }
        >
          <option value="own">own</option>
          <option value="licensed">licensed</option>
          <option value="trainer">trainer</option>
        </select>
        {form.source === 'licensed' && <p>Licensed content needs a written licence on file.</p>}

        {rows.map((row, index) => (
          <fieldset key={index}>
            <legend>Exercise {index + 1}</legend>
            <Field
              label={`Exercise ${index + 1} name`}
              maxLength={100}
              value={row.name}
              onChange={setRow(index, 'name')}
              required
            />
            <Field
              label={`Exercise ${index + 1} sets`}
              type="number"
              value={row.sets}
              onChange={setRow(index, 'sets')}
              required
            />
            <Field
              label={`Exercise ${index + 1} reps`}
              maxLength={50}
              value={row.reps}
              onChange={setRow(index, 'reps')}
              required
            />
            {rows.length > 1 && (
              <button type="button" onClick={() => setRows(rows.filter((_, i) => i !== index))}>
                Remove exercise {index + 1}
              </button>
            )}
          </fieldset>
        ))}
        <button type="button" onClick={() => setRows([...rows, emptyRow])}>
          Add exercise
        </button>
        <button type="submit">{editingId ? 'Save changes' : 'Save workout'}</button>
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

      {workouts.length === 0 && <p>No workouts yet.</p>}
      {workouts.map((workout) => {
        const approved = workout.status === 'approved';
        const verb = approved ? 'Hide' : 'Approve';
        return (
          <section key={workout.id} aria-label={workout.title}>
            <h2>
              {workout.title} <span className="status">{workout.status}</span>
            </h2>
            <p>{`${workout.category}, ${workout.level}, ${workout.durationMin} min, ${workout.source}`}</p>
            <ol>
              {workout.exercises.map((exercise, index) => (
                <li key={index}>{`${exercise.name}: ${exercise.sets} x ${exercise.reps}`}</li>
              ))}
            </ol>
            <button
              type="button"
              aria-label={`${verb} ${workout.title}`}
              onClick={() =>
                run(() => api.setWorkoutStatus(workout.id, approved ? 'hidden' : 'approved'))
              }
            >
              {verb}
            </button>
            <button type="button" aria-label={`Edit ${workout.title}`} onClick={() => edit(workout)}>
              Edit
            </button>
          </section>
        );
      })}
    </>
  );
}
