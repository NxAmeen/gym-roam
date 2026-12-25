import { createClient } from '@supabase/supabase-js';
import { describe, expect, it, vi } from 'vitest';

import { NoAnswer, supabaseApi } from './api';
import { contentPolicy } from './policy';

// The real client and the real `supabaseApi`, with only the network replaced.

const json = (body: unknown, headers: Record<string, string> = {}, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json', ...headers },
  });

const user = { id: 'u1', aud: 'authenticated', email: 'a@example.test', app_metadata: {}, user_metadata: {}, created_at: '2026-01-01T00:00:00Z' };
const session = {
  access_token: `x.${btoa(JSON.stringify({ sub: 'u1', exp: 4102444800 }))}.x`,
  token_type: 'bearer',
  expires_in: 3600,
  refresh_token: 'made-up',
  user,
};

function setUp(answer: (url: URL) => Response) {
  const fetch = vi.fn(async (input: RequestInfo | URL) => answer(new URL(String(input))));
  const client = createClient('http://backend.test', 'made-up-key', {
    global: { fetch },
    auth: { autoRefreshToken: false, persistSession: false },
  });
  return { api: supabaseApi(client), fetch };
}

/** A server that never gives more than `max` rows at once, like the real one. */
const serverWith = (total: number, max: number) => (url: URL) => {
  const from = Number(url.searchParams.get('offset') ?? 0);
  const wanted = Number(url.searchParams.get('limit') ?? total);
  const rows = Array.from({ length: Math.max(0, Math.min(wanted, max, total - from)) }, (_, i) => ({
    gym_location_id: `branch-${from + i}`,
    day: '2026-01-01',
    visits: 1,
  }));
  const range = rows.length ? `${from}-${from + rows.length - 1}` : '*';
  return json(rows, { 'content-range': `${range}/${total}` });
};

describe('long lists', () => {
  it.each([
    [0, 1000, 1],
    [1000, 1000, 1],
    [2300, 1000, 3],
    [250, 100, 3],
  ])('fetches all of %i rows when the server gives %i at once', async (total, max, requests) => {
    const { api, fetch } = setUp(serverWith(total, max));

    const counts = await api.visitCounts('2026-01-01', '2026-04-01');

    expect(new Set(counts.map((count) => count.locationId)).size).toBe(total);
    expect(counts.length).toBe(total);
    expect(fetch).toHaveBeenCalledTimes(requests);
  });

  it('fails as a whole when a later part fails, and never shows a short list', async () => {
    const good = serverWith(1500, 1000);
    const { api } = setUp((url) =>
      url.searchParams.get('offset') === '1000' ? json({ message: 'down' }, {}, 400) : good(url),
    );

    await expect(api.visitCounts('2026-01-01', '2026-04-01')).rejects.toBeTruthy();
  });
});

describe('a change with no answer', () => {
  it.each([502, 504])('is told apart from a refusal (%i)', async (status) => {
    const { api } = setUp(() => json({ message: 'gateway' }, {}, status));
    await expect(api.addPartner('New Gym')).rejects.toBeInstanceOf(NoAnswer);
  });

  it('is told apart when the connection drops', async () => {
    const { api } = setUp(() => {
      throw new TypeError('Failed to fetch');
    });
    await expect(api.addPartner('New Gym')).rejects.toBeInstanceOf(NoAnswer);
  });

  it('is not said when the database refused it', async () => {
    const { api } = setUp(() => json({ message: 'name_required', code: 'P0001' }, {}, 400));
    await expect(api.addPartner('')).rejects.toMatchObject({ message: 'name_required' });
  });
});

describe('signing out', () => {
  it('ends the sign-in on this computer even when the server fails', async () => {
    const { api } = setUp((url) =>
      url.pathname.endsWith('/logout') ? json({ msg: 'down' }, {}, 500) : json(session),
    );
    const ended = vi.fn();
    api.onSignedOut(ended);
    await api.signIn('a@example.test', 'made-up-password');
    expect(await api.hasSession()).toBe(true);

    await api.signOut();

    expect(await api.hasSession()).toBe(false);
    expect(ended).toHaveBeenCalled();
  });
});

describe('page policy', () => {
  it('lets the page talk to its own backend and nowhere else', () => {
    const policy = contentPolicy('https://project.supabase.test/some/path');

    expect(policy).toContain('connect-src https://project.supabase.test;');
    expect(policy).toContain("script-src 'self'");
    expect(policy).not.toMatch(/unsafe|\*/);
  });
});
