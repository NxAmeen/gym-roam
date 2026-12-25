import { Fragment, useCallback, useEffect, useId, useRef, useState, type FormEvent } from 'react';

import type {
  AdminApi,
  Details,
  Location,
  OwnerAccount,
  StaffAccount,
  Partner,
  SecondStep,
} from './api';
import { NoAnswer, noAnswerText } from './api';
import { Field } from './Field';
import { Billing, isStuck } from './Billing';
import { Flagged } from './Flagged';
import { RecordReports } from './RecordReports';
import { Ltr } from './Ltr';
import { Owner } from './Owner';
import { Programs } from './Programs';
import { Settlements } from './Settlements';
import { TwoStep } from './TwoStep';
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

type Access = 'loading' | 'failed' | 'signedOut' | 'none' | 'secondStep' | 'admin' | 'owner';

export function App({ api }: { api: AdminApi }) {
  const [access, setAccess] = useState<Access>('loading');
  const [step, setStep] = useState<Exclude<SecondStep, { needed: 'none' }>>();
  const [section, setSection] = useState<Section>('Gyms');

  const check = useCallback(async () => {
    try {
      if (!(await api.hasSession())) return setAccess('signedOut');
      // This only picks the view. The database checks rights on every call.
      const role = (await api.isAdmin()) ? 'admin' : (await api.isOwner()) ? 'owner' : 'none';
      if (role === 'none') return setAccess(role);
      const second = await api.secondStep();
      if (second.needed === 'none') return setAccess(role);
      setStep(second);
      setAccess('secondStep');
    } catch {
      // Still signed in, but the server did not answer.
      setAccess('failed');
    }
  }, [api]);

  useEffect(() => {
    void check();
  }, [check]);

  // The sign-in can end by itself, for example after a password change.
  useEffect(() => api.onSignedOut(() => setAccess('signedOut')), [api]);

  const signOut = async () => {
    try {
      await api.signOut();
    } finally {
      setAccess('signedOut');
    }
  };

  if (access === 'loading') return <p>Loading…</p>;
  if (access === 'signedOut') return <SignIn api={api} onSignedIn={check} />;
  if (access === 'failed') {
    return (
      <main>
        <h1>Gym dashboard</h1>
        <p role="alert">Could not open the dashboard. Check your connection.</p>
        <button type="button" onClick={check}>
          Try again
        </button>
        <button type="button" onClick={signOut}>
          Sign out
        </button>
      </main>
    );
  }

  return (
    <div className="shell">
      <aside className="sidebar">
        <p className="brand">Gym Roam</p>
        {access === 'admin' && (
          <AdminMenu api={api} section={section} onSelect={setSection} />
        )}
        <div className="account">
          <span>{roleNames[access]}</span>
          <button type="button" onClick={signOut}>
            Sign out
          </button>
        </div>
      </aside>
      <main>
        <header>
          <h1>
            {access === 'owner' && 'Your gym visits'}
            {access === 'admin' && 'Gym administration'}
            {access === 'secondStep' && 'Two-step sign-in'}
            {access === 'none' && 'Gym dashboard'}
          </h1>
        </header>
        {access === 'secondStep' && step && <TwoStep api={api} step={step} onDone={check} />}
        {access === 'admin' && (
          <>
            {section === 'Gyms' && <Gyms api={api} />}
            {section === 'Workouts' && <Workouts api={api} />}
            {section === 'Programs' && <Programs api={api} />}
            {section === 'Flagged visits' && <Flagged api={api} />}
            {section === 'Record reports' && <RecordReports api={api} />}
            {section === 'Settlements' && <Settlements api={api} />}
            {section === 'Billing' && <Billing api={api} />}
          </>
        )}
        {access === 'owner' && <Owner api={api} />}
        {access === 'none' && <p>This account is not an administrator or a gym owner.</p>}
      </main>
    </div>
  );
}

const roleNames: Record<Exclude<Access, 'loading' | 'failed' | 'signedOut'>, string> = {
  admin: 'Administrator',
  owner: 'Gym owner',
  secondStep: 'Signing in',
  none: 'No access',
};

const sections = [
  'Gyms',
  'Workouts',
  'Programs',
  'Flagged visits',
  'Record reports',
  'Settlements',
  'Billing',
] as const;
type Section = (typeof sections)[number];

function AdminMenu({
  api,
  section,
  onSelect,
}: {
  api: AdminApi;
  section: Section;
  onSelect: (section: Section) => void;
}) {
  const [flagged, setFlagged] = useState(0);
  const [stuck, setStuck] = useState(0);
  const [reports, setReports] = useState(0);
  const countId = useId();

  useEffect(() => {
    // Only hints for the menu. If one fails, that count is left off.
    // Read again each time a section is opened, so an answer given on one
    // page shows in the count by the time the next page is open.
    Promise.resolve()
      .then(() => api.listFlaggedVisits())
      .then((visits) => setFlagged(visits.length))
      .catch(() => setFlagged(0));
    Promise.resolve()
      .then(() => api.listBillingStops())
      .then((stops) => setStuck(stops.filter(isStuck).length))
      .catch(() => setStuck(0));
    Promise.resolve()
      .then(() => api.listRecordReports())
      .then((rows) => setReports(rows.filter((row) => row.status === 'open').length))
      .catch(() => setReports(0));
  }, [api, section]);

  const counts: Partial<Record<Section, { count: number; words: string }>> = {
    'Flagged visits': { count: flagged, words: 'waiting' },
    'Record reports': { count: reports, words: 'waiting' },
    Billing: { count: stuck, words: 'stuck' },
  };

  return (
    <nav aria-label="Sections">
      {sections.map((name, index) => {
        const hint = counts[name];
        const counted = hint !== undefined && hint.count > 0;
        const id = `${countId}-${index}`;
        return (
          <Fragment key={name}>
            <button
              type="button"
              aria-current={section === name ? 'page' : undefined}
              aria-describedby={counted ? id : undefined}
              onClick={() => onSelect(name)}
            >
              {name}
              {counted && (
                <span className="badge" aria-hidden="true">
                  {hint.count}
                </span>
              )}
            </button>
            {/* Read out as the button's description, so its name stays the section's name. */}
            {counted && (
              <span className="visually-hidden" id={id}>
                {`${hint.count} ${hint.words}`}
              </span>
            )}
          </Fragment>
        );
      })}
    </nav>
  );
}

/** The server could not be reached, so nothing was wrong with what was typed. */
const isOffline = (error: unknown) =>
  (error as { name?: string })?.name === 'AuthRetryableFetchError';

function SignIn({ api, onSignedIn }: { api: AdminApi; onSignedIn: () => Promise<void> }) {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [failed, setFailed] = useState<'offline' | 'refused'>();

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    setFailed(undefined);
    try {
      await api.signIn(email.trim(), password);
      await onSignedIn();
    } catch (error) {
      // Keep the message generic. Do not reveal whether the email exists.
      setFailed(isOffline(error) ? 'offline' : 'refused');
    }
  };

  return (
    <main>
      <h1>Gym dashboard</h1>
      <form onSubmit={submit}>
        <Field label="Email" type="email" value={email} onChange={setEmail} required />
        <Field label="Password" type="password" value={password} onChange={setPassword} required />
        {failed && (
          <p role="alert">
            {failed === 'offline'
              ? 'No connection. Try again.'
              : 'Sign-in failed. Check your email and password.'}
          </p>
        )}
        <button type="submit">Sign in</button>
      </form>
    </main>
  );
}

function messageFor(error: unknown): string {
  if (error instanceof NoAnswer) return noAnswerText;
  const code = (error as { message?: string })?.message;
  if (code === 'details_required') {
    return 'Add a licence number, a contact name, and an email or phone first.';
  }
  if (code === 'account_not_found') {
    return 'No account has that email. Ask them to sign up in the app first.';
  }
  return 'Something went wrong. Try again.';
}

type Run = (action: () => Promise<void>) => Promise<boolean>;

/** Who may check members in at one branch. */
function DeskStaff({
  api,
  run,
  location,
  staff,
}: {
  api: AdminApi;
  run: Run;
  location: Location;
  staff: StaffAccount[];
}) {
  const [email, setEmail] = useState('');

  const add = async (event: FormEvent) => {
    event.preventDefault();
    if (await run(() => api.addStaff(location.id, email.trim()))) setEmail('');
  };

  return (
    <div className="desk-staff" data-branch={location.id}>
      <h4>Desk staff</h4>
      {staff.length === 0 && <p>No desk staff yet.</p>}
      <ul>
        {staff.map((person) => (
          <li key={person.userId}>
            <span>
              <Ltr>{person.email}</Ltr>
            </span>
            <button
              type="button"
              aria-label={`Remove ${person.email} from the desk at ${location.name}`}
              onClick={() => run(() => api.removeStaff(location.id, person.userId))}
            >
              Remove
            </button>
          </li>
        ))}
      </ul>
      <form onSubmit={add}>
        <Field
          label={`Desk staff email for ${location.name}`}
          type="email"
          value={email}
          onChange={setEmail}
          required
        />
        <button type="submit" aria-label={`Add staff to ${location.name}`}>
          Add staff
        </button>
      </form>
    </div>
  );
}

function Gyms({ api }: { api: AdminApi }) {
  const [data, setData] = useState<{
    partners: Partner[];
    locations: Location[];
    owners: OwnerAccount[];
    staff: StaffAccount[];
  }>();
  const [loadFailed, setLoadFailed] = useState(false);
  const [problem, setProblem] = useState('');
  const [name, setName] = useState('');

  const load = useCallback(async () => {
    try {
      const [partners, locations, owners, staff] = await Promise.all([
        api.listPartners(),
        api.listLocations(),
        api.listOwners(),
        api.listStaff(),
      ]);
      setData({ partners, locations, owners, staff });
      setLoadFailed(false);
    } catch {
      setLoadFailed(true);
    }
  }, [api]);

  useEffect(() => {
    void load();
  }, [load]);

  // A second click while the first is still being saved would save it twice.
  const busy = useRef(false);

  // Every change reloads, so the page shows what the database actually holds.
  const run: Run = async (action) => {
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
        <p role="alert">Could not load the gyms.</p>
        <button type="button" onClick={load}>
          Try again
        </button>
      </>
    );
  }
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
        <Field label="Business name" value={name} onChange={setName} required maxLength={200} />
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
          owners={data.owners.filter((owner) => owner.partnerId === partner.id)}
          staff={data.staff}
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
  owners,
  staff,
}: {
  api: AdminApi;
  run: Run;
  partner: Partner;
  locations: Location[];
  owners: OwnerAccount[];
  staff: StaffAccount[];
}) {
  const [details, setDetails] = useState<Details>({
    tradeLicenceNumber: partner.tradeLicenceNumber ?? '',
    contactName: partner.contactName ?? '',
    contactEmail: partner.contactEmail ?? '',
    contactPhone: partner.contactPhone ?? '',
  });
  const [branch, setBranch] = useState({ name: '', emirate: emirates[0], address: '' });
  const emirateId = useId();
  const [ownerEmail, setOwnerEmail] = useState('');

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

  const addOwner = async (event: FormEvent) => {
    event.preventDefault();
    if (await run(() => api.addOwner(partner.id, ownerEmail.trim()))) setOwnerEmail('');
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
          ltr
          maxLength={50}
          value={details.tradeLicenceNumber}
          onChange={set('tradeLicenceNumber')}
        />
        <Field
          label="Contact name"
          value={details.contactName}
          onChange={set('contactName')}
          maxLength={100}
        />
        <Field
          label="Contact email"
          type="email"
          maxLength={254}
          value={details.contactEmail}
          onChange={set('contactEmail')}
        />
        <Field
          label="Contact phone"
          ltr
          maxLength={30}
          value={details.contactPhone}
          onChange={set('contactPhone')}
        />
        <button type="submit">Save details</button>
      </form>

      <h3>Owners</h3>
      <ul>
        {owners.map((owner) => (
          <li key={owner.userId}>
            <span>
              <Ltr>{owner.email}</Ltr>
            </span>
            <button
              type="button"
              aria-label={`Remove ${owner.email} from ${partner.legalName}`}
              onClick={() => run(() => api.removeOwner(partner.id, owner.userId))}
            >
              Remove
            </button>
          </li>
        ))}
      </ul>
      <form onSubmit={addOwner}>
        <Field
          label="Owner email"
          type="email"
          value={ownerEmail}
          onChange={setOwnerEmail}
          required
        />
        <button type="submit">Add owner</button>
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
              <DeskStaff
                api={api}
                run={run}
                location={location}
                staff={staff.filter((person) => person.locationId === location.id)}
              />
            </li>
          );
        })}
      </ul>

      <form onSubmit={addBranch}>
        <Field
          label="Branch name"
          maxLength={100}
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
          maxLength={300}
          value={branch.address}
          onChange={(address) => setBranch({ ...branch, address })}
          required
        />
        <button type="submit">Add branch</button>
      </form>
    </section>
  );
}
