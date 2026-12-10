import { useCallback, useEffect, useId, useState, type FormEvent } from 'react';

import type { AdminApi, Details, Location, Partner } from './api';
import { Field } from './Field';
import { Workouts } from './Workouts';

const emirates = [
  'Abu Dhabi',
  'Dubai',
  'Sharjah',
  'Ajman',
  'Umm Al Quwain',
  'Ras Al Khaimah',
  'Fujairah',
];

type Access = 'loading' | 'signedOut' | 'notAdmin' | 'admin';

export function App({ api }: { api: AdminApi }) {
  const [access, setAccess] = useState<Access>('loading');

  const check = useCallback(async () => {
    try {
      if (!(await api.hasSession())) return setAccess('signedOut');
      setAccess((await api.isAdmin()) ? 'admin' : 'notAdmin');
    } catch {
      setAccess('signedOut');
    }
  }, [api]);

  useEffect(() => {
    void check();
  }, [check]);

  const signOut = async () => {
    await api.signOut();
    setAccess('signedOut');
  };

  if (access === 'loading') return <p>Loading…</p>;
  if (access === 'signedOut') return <SignIn api={api} onSignedIn={check} />;

  return (
    <main>
      <header>
        <h1>Gym administration</h1>
        <button type="button" onClick={signOut}>
          Sign out
        </button>
      </header>
      {access === 'admin' ? <Sections api={api} /> : <p>This account is not an administrator.</p>}
    </main>
  );
}

function Sections({ api }: { api: AdminApi }) {
  const [section, setSection] = useState<'Gyms' | 'Workouts'>('Gyms');
  return (
    <>
      <nav>
        {(['Gyms', 'Workouts'] as const).map((name) => (
          <button
            key={name}
            type="button"
            aria-current={section === name ? 'page' : undefined}
            onClick={() => setSection(name)}
          >
            {name}
          </button>
        ))}
      </nav>
      {section === 'Gyms' ? <Gyms api={api} /> : <Workouts api={api} />}
    </>
  );
}

function SignIn({ api, onSignedIn }: { api: AdminApi; onSignedIn: () => Promise<void> }) {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [failed, setFailed] = useState(false);

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    setFailed(false);
    try {
      await api.signIn(email.trim(), password);
      await onSignedIn();
    } catch {
      // Keep the message generic. Do not reveal whether the email exists.
      setFailed(true);
    }
  };

  return (
    <main>
      <h1>Gym administration</h1>
      <form onSubmit={submit}>
        <Field label="Email" type="email" value={email} onChange={setEmail} required />
        <Field label="Password" type="password" value={password} onChange={setPassword} required />
        {failed && <p role="alert">Sign-in failed. Check your email and password.</p>}
        <button type="submit">Sign in</button>
      </form>
    </main>
  );
}

function messageFor(error: unknown): string {
  const code = (error as { message?: string })?.message;
  if (code === 'details_required') {
    return 'Add a licence number, a contact name, and an email or phone first.';
  }
  return 'Something went wrong. Try again.';
}

type Run = (action: () => Promise<void>) => Promise<boolean>;

function Gyms({ api }: { api: AdminApi }) {
  const [data, setData] = useState<{ partners: Partner[]; locations: Location[] }>();
  const [loadFailed, setLoadFailed] = useState(false);
  const [problem, setProblem] = useState('');
  const [name, setName] = useState('');

  const load = useCallback(async () => {
    try {
      const [partners, locations] = await Promise.all([api.listPartners(), api.listLocations()]);
      setData({ partners, locations });
      setLoadFailed(false);
    } catch {
      setLoadFailed(true);
    }
  }, [api]);

  useEffect(() => {
    void load();
  }, [load]);

  // Every change reloads, so the page shows what the database actually holds.
  const run: Run = async (action) => {
    setProblem('');
    try {
      await action();
      await load();
      return true;
    } catch (error) {
      setProblem(messageFor(error));
      return false;
    }
  };

  if (loadFailed) return <p role="alert">Could not load the gyms.</p>;
  if (!data) return <p>Loading…</p>;

  const addBusiness = async (event: FormEvent) => {
    event.preventDefault();
    if (await run(() => api.addPartner(name))) setName('');
  };

  return (
    <>
      {problem && (
        <p role="alert" className="problem">
          {problem}
        </p>
      )}
      <form onSubmit={addBusiness}>
        <Field label="Business name" value={name} onChange={setName} required />
        <button type="submit">Add business</button>
      </form>
      {data.partners.length === 0 && <p>No gym businesses yet.</p>}
      {data.partners.map((partner) => (
        <Business
          key={partner.id}
          api={api}
          run={run}
          partner={partner}
          locations={data.locations.filter((location) => location.partnerId === partner.id)}
        />
      ))}
    </>
  );
}

function Business({
  api,
  run,
  partner,
  locations,
}: {
  api: AdminApi;
  run: Run;
  partner: Partner;
  locations: Location[];
}) {
  const [details, setDetails] = useState<Details>({
    tradeLicenceNumber: partner.tradeLicenceNumber ?? '',
    contactName: partner.contactName ?? '',
    contactEmail: partner.contactEmail ?? '',
    contactPhone: partner.contactPhone ?? '',
  });
  const [branch, setBranch] = useState({ name: '', emirate: emirates[0], address: '' });
  const emirateId = useId();

  const set = (key: keyof Details) => (value: string) => setDetails({ ...details, [key]: value });

  const saveDetails = (event: FormEvent) => {
    event.preventDefault();
    void run(() => api.saveDetails(partner.id, details));
  };

  const addBranch = async (event: FormEvent) => {
    event.preventDefault();
    if (await run(() => api.addLocation(partner.id, branch))) {
      setBranch({ name: '', emirate: branch.emirate, address: '' });
    }
  };

  const active = partner.status === 'active';

  return (
    <section aria-label={partner.legalName}>
      <h2>
        {partner.legalName} <span className="status">{partner.status}</span>
      </h2>
      <button
        type="button"
        aria-label={`${active ? 'Suspend' : 'Activate'} ${partner.legalName}`}
        onClick={() =>
          run(() => api.setPartnerStatus(partner.id, active ? 'suspended' : 'active'))
        }
      >
        {active ? 'Suspend' : 'Activate'}
      </button>

      <form onSubmit={saveDetails}>
        <Field
          label="Trade licence number"
          value={details.tradeLicenceNumber}
          onChange={set('tradeLicenceNumber')}
        />
        <Field label="Contact name" value={details.contactName} onChange={set('contactName')} />
        <Field
          label="Contact email"
          type="email"
          value={details.contactEmail}
          onChange={set('contactEmail')}
        />
        <Field label="Contact phone" value={details.contactPhone} onChange={set('contactPhone')} />
        <button type="submit">Save details</button>
      </form>

      <h3>Branches</h3>
      <ul>
        {locations.map((location) => {
          const approved = location.status === 'approved';
          const verb = approved ? 'Suspend' : 'Approve';
          return (
            <li key={location.id}>
              <strong>{location.name}</strong>
              <span>{`${location.emirate}, ${location.address}`}</span>
              <span className="status">{location.status}</span>
              <button
                type="button"
                aria-label={`${verb} ${location.name}`}
                onClick={() =>
                  run(() =>
                    api.setLocationStatus(location.id, approved ? 'suspended' : 'approved'),
                  )
                }
              >
                {verb}
              </button>
            </li>
          );
        })}
      </ul>

      <form onSubmit={addBranch}>
        <Field
          label="Branch name"
          value={branch.name}
          onChange={(name) => setBranch({ ...branch, name })}
          required
        />
        <label htmlFor={emirateId}>Emirate</label>
        <select
          id={emirateId}
          value={branch.emirate}
          onChange={(event) => setBranch({ ...branch, emirate: event.target.value })}
        >
          {emirates.map((emirate) => (
            <option key={emirate}>{emirate}</option>
          ))}
        </select>
        <Field
          label="Address"
          value={branch.address}
          onChange={(address) => setBranch({ ...branch, address })}
          required
        />
        <button type="submit">Add branch</button>
      </form>
    </section>
  );
}
