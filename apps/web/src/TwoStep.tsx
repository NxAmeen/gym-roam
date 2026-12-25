import { useState, type FormEvent } from 'react';

import type { AdminApi, SecondStep, Setup } from './api';
import { isOffline } from './api';
import { Field } from './Field';

/** Asks for the code from an authenticator app, setting one up first if needed. */
export function TwoStep({
  api,
  step,
  onDone,
}: {
  api: AdminApi;
  step: Exclude<SecondStep, { needed: 'none' }>;
  onDone: () => Promise<void>;
}) {
  const [setup, setSetup] = useState<Setup>();
  const [code, setCode] = useState('');
  const [problem, setProblem] = useState('');

  const factorId = step.needed === 'code' ? step.factorId : setup?.factorId;

  // Started by a click, so it happens once and never behind the person's back.
  const start = async () => {
    setProblem('');
    try {
      setSetup(await api.startSetup());
    } catch {
      setProblem('Could not start setup. Try again.');
    }
  };

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    setProblem('');
    try {
      await api.verifyCode(factorId!, code.replace(/\s/g, ''));
      await onDone();
    } catch (error) {
      setProblem(
        isOffline(error)
          ? 'No connection. Try again.'
          : 'That code did not work. Check the app and try again.',
      );
    }
  };

  return (
    <>
      {problem && <p role="alert">{problem}</p>}
      {!factorId && (
        <>
          <p>
            To protect gym data, you need an authenticator app such as Google Authenticator on your
            phone.
          </p>
          <button type="button" onClick={start}>
            Set up authenticator app
          </button>
        </>
      )}
      {factorId && (
        <form onSubmit={submit}>
          {setup ? (
            <>
              <p>Scan this with your authenticator app, then type the code it shows.</p>
              <img src={setup.qrCode} alt="QR code for your authenticator app" width="200" />
              <p>
                Cannot scan? Type this key into the app: <code dir="ltr">{setup.secret}</code>
              </p>
            </>
          ) : (
            <p>Type the code from your authenticator app.</p>
          )}
          <Field label="6-digit code" ltr value={code} onChange={setCode} required />
          <button type="submit">Confirm code</button>
        </form>
      )}
    </>
  );
}
