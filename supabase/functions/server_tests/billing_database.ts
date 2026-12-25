// The real payment handlers and the real local database. Only Stripe itself is
// a fake. Not part of `deno test`; run it by name (see functions-server-tests.yml).
// All people and ids are made up, and new on each run.
import assert from 'node:assert/strict';
import { createClient } from '@supabase/supabase-js';
import Stripe from 'stripe';

import {
  makeCancelHandler,
  makeCheckoutHandler,
  makeStopHandler,
  makeVerifier,
  makeWebhookHandler,
  type StripeApi,
} from '../_shared/billing.ts';
import { cryptoProvider, supabaseAuth, supabaseStopStore, supabaseStore } from '../_shared/live.ts';

const cli = (Deno.env.get('SUPABASE_CLI') ?? 'npx supabase').split(' ');

/** The local address and keys. Never printed. */
async function localStack(): Promise<{ url: string; serviceKey: string; browserKey: string }> {
  const args = [...cli, 'status', '--output-format', 'json'];
  const command = Deno.build.os === 'windows' ? ['cmd', '/c', ...args] : args;
  const { success, stdout } = await new Deno.Command(command[0], {
    args: command.slice(1),
    env: { SUPABASE_EXPERIMENTAL_STACK: '1' },
    stderr: 'null',
  }).output();
  const out = new TextDecoder().decode(stdout);
  if (!success) throw new Error('supabase status failed. Is the local stack running?');
  const values: Record<string, string> = {};
  const json = out.match(/\{[\s\S]*\}/);
  if (json) {
    try {
      const status = JSON.parse(json[0]);
      Object.assign(values, status.env ?? status);
    } catch {
      // Read as KEY="value" lines below, as the CLI prints them in CI.
    }
  }
  for (const [, name, value] of out.matchAll(/^([A-Z_]+)="?([^"\r\n]*)"?\s*$/gm)) values[name] ??= value;
  const url = values.API_URL;
  const serviceKey = values.SECRET_KEY ?? values.SERVICE_ROLE_KEY;
  const browserKey = values.PUBLISHABLE_KEY ?? values.ANON_KEY;
  if (!url || !serviceKey || !browserKey) throw new Error('Local Supabase is not running.');
  if (!/^http:\/\/(127\.0\.0\.1|localhost):/.test(url)) {
    throw new Error('Refusing to run these tests against a non-local database.');
  }
  return { url, serviceKey, browserKey };
}

const stack = await localStack();
const options = { auth: { persistSession: false, autoRefreshToken: false } };
const db = createClient(stack.url, stack.serviceKey, options);
const run = crypto.randomUUID().slice(0, 8);
const price = `price_${run}`;
const password = crypto.randomUUID();

const secret = 'whsec_test_made_up_for_tests_only';
const stripeLib = new Stripe('sk_test_placeholder_not_a_key', {
  httpClient: Stripe.createFetchHttpClient(),
});

function must<T>(result: { data: T; error: { message: string } | null }): NonNullable<T> {
  if (result.error) throw new Error(result.error.message);
  return result.data as NonNullable<T>;
}

/** What Stripe holds, kept in memory. */
class PretendStripe implements StripeApi {
  subscriptions = new Map<string, { customer: string; status: string; ending: boolean }>();
  sessions = new Map<string, { customer: string; open: boolean }>();
  created: string[] = [];
  gone: string[] = [];

  createCustomer() {
    const id = `cus_${crypto.randomUUID()}`;
    this.created.push(id);
    return Promise.resolve({ id });
  }
  createCheckoutSession(params: { customer: string }) {
    const id = `cs_${crypto.randomUUID()}`;
    this.sessions.set(id, { customer: params.customer, open: true });
    return Promise.resolve({ url: `https://checkout.stripe.test/${id}` });
  }
  createPortalSession() {
    return Promise.resolve({ url: 'https://billing.stripe.test/p' });
  }
  updateSubscription(id: string, params: { cancel_at_period_end: boolean }) {
    this.subscriptions.get(id)!.ending = params.cancel_at_period_end;
    return Promise.resolve();
  }
  hasLiveSubscription(customer: string) {
    return Promise.resolve(
      [...this.subscriptions.values()].some((s) => s.customer === customer && s.status === 'active'),
    );
  }
  expireOpenCheckouts(customer: string) {
    for (const session of this.sessions.values()) {
      if (session.customer === customer) session.open = false;
    }
    return Promise.resolve();
  }
  cancelSubscription(id: string) {
    this.gone.push(id);
    const found = this.subscriptions.get(id);
    if (found) found.status = 'canceled';
    return Promise.resolve();
  }
  retrieveSubscription(id: string) {
    const found = this.subscriptions.get(id);
    if (!found) return Promise.reject(Object.assign(new Error('gone'), { code: 'resource_missing' }));
    return Promise.resolve({
      id,
      customer: found.customer,
      status: found.status,
      cancel_at_period_end: found.ending,
      items: { data: [{ current_period_end: Math.floor(Date.now() / 1000) + 30 * 86400 }] },
    } as unknown as Stripe.Subscription);
  }
}

const stripe = new PretendStripe();
const store = supabaseStore(db);
const webhook = makeWebhookHandler({
  verify: makeVerifier(stripeLib, secret, cryptoProvider),
  store,
  subscriptions: stripe,
});

/** Sends a signed message, as Stripe does. Returns the answer's status. */
async function send(type: string, object: Record<string, unknown>, id = `evt_${crypto.randomUUID()}`) {
  const payload = JSON.stringify({ id, object: 'event', type, data: { object } });
  const signature = await stripeLib.webhooks.generateTestHeaderStringAsync({
    payload,
    secret,
    cryptoProvider,
  });
  const response = await webhook(
    new Request('http://localhost/stripe-webhook', {
      method: 'POST',
      headers: { 'stripe-signature': signature },
      body: payload,
    }),
  );
  await response.body?.cancel();
  return response.status;
}

const changed = (sub: string, type = 'updated') =>
  send(`customer.subscription.${type}`, { id: sub, customer: stripe.subscriptions.get(sub)!.customer });

const paid = (customer: string, sub: string, invoice: string) => {
  const now = Math.floor(Date.now() / 1000);
  return send('invoice.paid', {
    id: invoice,
    customer,
    currency: 'aed',
    amount_paid: 29900,
    total_taxes: [{ amount: 1424 }],
    parent: { type: 'subscription_details', subscription_details: { subscription: sub } },
    lines: {
      data: [{
        period: { start: now - 60, end: now + 30 * 86400 },
        pricing: { price_details: { price } },
      }],
    },
  });
};

const completed = (member: string, customer: string, sub: string) =>
  send('checkout.session.completed', {
    mode: 'subscription',
    client_reference_id: member,
    customer,
    subscription: sub,
  });

const newId = (kind: string) => `${kind}_${crypto.randomUUID().slice(0, 13)}`;

function startSubscription(customer: string) {
  const id = newId('sub');
  stripe.subscriptions.set(id, { customer, status: 'active', ending: false });
  return id;
}

const consent = must(
  await db.from('consent_versions').select('version').eq('is_current', true).single(),
).version as string;
must(await db.from('plans').insert({
  name: `Functions plan ${run}`,
  price: 1,
  is_active: true,
  stripe_price_id: price,
}).select('id'));

async function newMember(name: string) {
  const email = `fn-${name}-${run}@example.test`;
  const made = await db.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { consent_version: consent },
  });
  const client = createClient(stack.url, stack.browserKey, options);
  const signIn = await client.auth.signInWithPassword({ email, password });
  if (!made.data.user || !signIn.data.session) throw new Error(`Could not create ${email}`);
  const token = signIn.data.session.access_token;
  const request = () =>
    new Request('http://localhost/', {
      method: 'POST',
      headers: { authorization: `Bearer ${token}` },
    });
  return { id: made.data.user.id, client, request };
}

/** A member whose first payment went through, with every message delivered. */
async function payingMember(name: string) {
  const member = await newMember(name);
  const customer = newId('cus');
  await store.link(member.id, customer, null);
  const sub = startSubscription(customer);
  assert.equal(await completed(member.id, customer, sub), 200);
  assert.equal(await paid(customer, sub, newId('in')), 200);
  assert.equal(await changed(sub, 'created'), 200);
  return { ...member, customer, sub };
}

const billing = async (member: string) =>
  must(await db.from('member_billing').select().eq('member_id', member).single());

const auth = supabaseAuth(db);
const join = makeCheckoutHandler({ auth, store, stripe, returnUrl: 'https://example.test' });
const stopRenewal = makeCancelHandler({ auth, store, stripe });
const stopErased = makeStopHandler({ secret: 'made-up', store: supabaseStopStore(db), stripe });
const runStops = async () => {
  const response = await stopErased(
    new Request('http://localhost/', {
      method: 'POST',
      headers: { 'x-billing-stop-secret': 'made-up' },
    }),
  );
  assert.equal(response.status, 200);
  await response.body?.cancel();
};
const erase = async (member: string) => {
  const { error } = await db.auth.admin.deleteUser(member);
  assert.equal(error, null);
};

// The clients keep timers and sockets open between tests.
const test = (name: string, fn: () => Promise<void>) =>
  Deno.test({ name, fn, sanitizeOps: false, sanitizeResources: false });

// The plan must not stay on sale for whatever runs next on this database.
Deno.test.afterAll(async () => {
  await db.from('plans').update({ is_active: false }).eq('stripe_price_id', price);
});

test('paying makes a member, and a repeated message adds nothing', async () => {
  const member = await payingMember('pays');
  const invoice = newId('in');
  assert.equal(await paid(member.customer, member.sub, invoice), 200);
  assert.equal(await paid(member.customer, member.sub, invoice), 200);
  const periods = must(
    await db.from('subscriptions').select('amount_aed, tax_aed').eq('stripe_invoice_id', invoice),
  );
  assert.deepEqual(periods, [{ amount_aed: 299, tax_aed: 14.24 }]);
  const [mine] = must(await member.client.rpc('my_membership')) as { is_member: boolean }[];
  assert.equal(mine.is_member, true);
  const [status] = must(await member.client.rpc('my_billing')) as { status: string }[];
  assert.equal(status.status, 'active');
});

test('a message with a price we do not sell is refused, so Stripe sends it again', async () => {
  const member = await payingMember('price');
  const answer = await send('invoice.paid', {
    id: newId('in'),
    customer: member.customer,
    currency: 'aed',
    amount_paid: 100,
    parent: { subscription_details: { subscription: member.sub } },
    lines: { data: [{ period: { start: 1, end: 2 }, pricing: { price_details: { price: 'price_x' } } }] },
  });
  assert.equal(answer, 500);
});

test('late messages about an old subscription never replace the new one', async () => {
  const member = await payingMember('rejoins');
  const old = member.sub;
  stripe.subscriptions.get(old)!.status = 'canceled';
  assert.equal(await changed(old, 'deleted'), 200);
  assert.equal((await billing(member.id)).status, 'canceled');

  const fresh = startSubscription(member.customer);
  assert.equal(await completed(member.id, member.customer, fresh), 200);
  assert.equal(await paid(member.customer, fresh, newId('in')), 200);
  assert.equal(await changed(fresh, 'created'), 200);

  // Stripe sends old messages again for up to three days.
  assert.equal(await changed(old, 'deleted'), 200);
  assert.equal(await completed(member.id, member.customer, old), 200);
  assert.equal(await paid(member.customer, old, newId('in')), 200);

  const now = await billing(member.id);
  assert.equal(now.stripe_subscription_id, fresh);
  assert.equal(now.status, 'active');
});

test('erasing a member who paid twice stops both subscriptions', async () => {
  const member = await payingMember('twice');
  const second = startSubscription(member.customer);
  assert.equal(await completed(member.id, member.customer, second), 200);
  assert.equal(await paid(member.customer, second, newId('in')), 200);
  assert.equal(await changed(second, 'created'), 200);

  await erase(member.id);
  await runStops();
  assert.equal(stripe.subscriptions.get(member.sub)!.status, 'canceled');
  assert.equal(stripe.subscriptions.get(second)!.status, 'canceled');
});

test('asking for deletion ends renewal on both subscriptions', async () => {
  const member = await payingMember('closing');
  const second = startSubscription(member.customer);
  assert.equal(await changed(second, 'created'), 200);
  const response = await stopRenewal(member.request());
  assert.deepEqual(await response.json(), { cancelled: true });
  assert.equal(stripe.subscriptions.get(member.sub)!.ending, true);
  assert.equal(stripe.subscriptions.get(second)!.ending, true);
});

test('when the first of two subscriptions ends, the other one takes its place', async () => {
  const member = await payingMember('one-ends');
  const second = startSubscription(member.customer);
  assert.equal(await changed(second, 'created'), 200);
  stripe.subscriptions.get(member.sub)!.status = 'canceled';
  assert.equal(await changed(member.sub, 'deleted'), 200);
  const now = await billing(member.id);
  assert.equal(now.stripe_subscription_id, second);
  assert.equal(now.status, 'active');
});

test("Stripe's own cancelled message for an erased member is accepted", async () => {
  const member = await payingMember('erased');
  await erase(member.id);
  await runStops();
  assert.equal(stripe.subscriptions.get(member.sub)!.status, 'canceled');
  assert.equal(await changed(member.sub, 'deleted'), 200);
  // Money taken from someone we cannot find must stay visible as a failure.
  assert.equal(await paid(member.customer, member.sub, newId('in')), 500);
});

test('two taps on Join use one Stripe customer', async () => {
  const member = await newMember('taps');
  const answers = await Promise.all([join(member.request()), join(member.request())]);
  for (const answer of answers) {
    assert.equal(answer.status, 200);
    await answer.body?.cancel();
  }
  const { stripe_customer_id: kept } = await billing(member.id);
  const used = [...stripe.sessions.values()].filter((s) => stripe.created.includes(s.customer));
  assert.ok(used.length >= 2);
  assert.deepEqual([...new Set(used.map((s) => s.customer))], [kept]);
});

test('opening the payment page again closes the first one', async () => {
  const member = await newMember('reopens');
  const first = await (await join(member.request())).json();
  const second = await (await join(member.request())).json();
  const session = (link: { url: string }) => stripe.sessions.get(link.url.split('/').pop()!)!;
  assert.equal(session(first).open, false);
  assert.equal(session(second).open, true);
});

test('someone who just paid cannot start a second payment before the message arrives', async () => {
  const member = await newMember('fast');
  await (await join(member.request())).body?.cancel();
  startSubscription((await billing(member.id)).stripe_customer_id);
  const answer = await join(member.request());
  assert.equal(answer.status, 409);
  assert.deepEqual(await answer.json(), { error: 'already_paying' });
});
