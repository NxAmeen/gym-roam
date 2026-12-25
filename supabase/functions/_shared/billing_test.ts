// Tests for the Stripe Edge Functions (ADR-004). No network: Stripe's API and
// the database are fakes. Webhook signatures use Stripe's own library with a
// made-up test secret, so the real signature check is exercised.
import assert from 'node:assert/strict';
import Stripe from 'stripe';

import {
  type BillingStore,
  type MemberState,
  type PaidPeriod,
  type StatusUpdate,
  type StopStore,
  type StopStripe,
  type StripeApi,
  type SubscriptionSource,
  isAlreadyGone,
  makeCancelHandler,
  makeCheckoutHandler,
  makePortalHandler,
  makeStopHandler,
  makeVerifier,
  makeWebhookHandler,
  mapStatus,
} from './billing.ts';

const secret = 'whsec_test_made_up_for_tests_only';
const stripeLib = new Stripe('sk_test_placeholder_not_a_key', {
  httpClient: Stripe.createFetchHttpClient(),
});
const cryptoProvider = Stripe.createSubtleCryptoProvider();
const verify = makeVerifier(stripeLib, secret, cryptoProvider);

class FakeStore implements BillingStore {
  seen = new Set<string>();
  claimed: string[] = [];
  links: [string, string, string | null][] = [];
  periods: PaidPeriod[] = [];
  statuses: StatusUpdate[] = [];
  customers = new Map<string, string>();
  state: MemberState = { closing: false, consentNeeded: false, billingStatus: null, subscriptionId: null, extraSubscriptionIds: [] };
  priceId: string | null = 'price_1';
  fail = false;

  eventSeen(id: string) {
    return Promise.resolve(this.seen.has(id));
  }
  claimEvent(id: string) {
    this.seen.add(id);
    this.claimed.push(id);
    return Promise.resolve();
  }
  customerFor(member: string) {
    return Promise.resolve(this.customers.get(member) ?? null);
  }
  link(member: string, customer: string, subscription: string | null) {
    this.customers.set(member, customer);
    this.links.push([member, customer, subscription]);
    return Promise.resolve();
  }
  recordPaidPeriod(period: PaidPeriod) {
    if (this.fail) return Promise.reject(new Error('database unavailable'));
    this.periods.push(period);
    return Promise.resolve();
  }
  setStatus(update: StatusUpdate) {
    if (this.fail) return Promise.reject(new Error('database unavailable'));
    this.statuses.push(update);
    return Promise.resolve();
  }
  activePriceId() {
    return Promise.resolve(this.priceId);
  }
  memberState() {
    return Promise.resolve(this.state);
  }
}

class FakeStripe implements StripeApi {
  createdCustomers: Record<string, unknown>[] = [];
  sessions: Record<string, unknown>[] = [];
  portals: Record<string, unknown>[] = [];
  updates: [string, Record<string, unknown>][] = [];

  createCustomer(params: { metadata: Record<string, string> }) {
    this.createdCustomers.push(params);
    return Promise.resolve({ id: 'cus_new' });
  }
  createCheckoutSession(params: Record<string, unknown>) {
    this.sessions.push(params);
    return Promise.resolve({ url: 'https://checkout.stripe.test/s/1' });
  }
  createPortalSession(params: Record<string, unknown>) {
    this.portals.push(params);
    return Promise.resolve({ url: 'https://billing.stripe.test/p/1' });
  }
  live = false;
  expired: string[] = [];

  updateSubscription(id: string, params: Record<string, unknown>) {
    this.updates.push([id, params]);
    return id === 'sub_broken' ? Promise.reject(new Error('stripe down')) : Promise.resolve();
  }
  hasLiveSubscription() {
    return Promise.resolve(this.live);
  }
  expireOpenCheckouts(customer: string) {
    this.expired.push(customer);
    return Promise.resolve();
  }
}

async function signed(event: Record<string, unknown>, options: { secret?: string; timestamp?: number } = {}) {
  const payload = JSON.stringify(event);
  const header = await stripeLib.webhooks.generateTestHeaderStringAsync({
    payload,
    secret: options.secret ?? secret,
    timestamp: options.timestamp,
    cryptoProvider,
  });
  return new Request('http://localhost/stripe-webhook', {
    method: 'POST',
    headers: { 'stripe-signature': header },
    body: payload,
  });
}

const event = (id: string, type: string, object: Record<string, unknown>) => ({
  id,
  object: 'event',
  type,
  data: { object },
});

const paidInvoice = (overrides: Record<string, unknown> = {}) => ({
  id: 'in_1',
  object: 'invoice',
  customer: 'cus_1',
  currency: 'aed',
  amount_paid: 29900,
  total_taxes: [{ amount: 1424 }],
  parent: { type: 'subscription_details', subscription_details: { subscription: 'sub_1' } },
  lines: {
    data: [{
      period: { start: 1798761600, end: 1801440000 },
      pricing: { price_details: { price: 'price_1' } },
    }],
  },
  ...overrides,
});

const subscription = (status: string, overrides: Record<string, unknown> = {}) => ({
  id: 'sub_1',
  object: 'subscription',
  customer: 'cus_1',
  status,
  cancel_at_period_end: false,
  items: { data: [{ current_period_end: 1801440000 }] },
  ...overrides,
});

/** Stripe's current copy of a subscription, as the webhook looks it up. */
class FakeSubscriptions implements SubscriptionSource {
  latest: Record<string, unknown> | null = null;
  error: unknown = null;
  asked: string[] = [];
  retrieveSubscription(id: string) {
    this.asked.push(id);
    if (this.error) return Promise.reject(this.error);
    if (!this.latest) return Promise.reject(new Error('no subscription set in the fake'));
    return Promise.resolve(this.latest as unknown as Stripe.Subscription);
  }
}

const subscriptionsNow = (latest: Record<string, unknown>) => {
  const fake = new FakeSubscriptions();
  fake.latest = latest;
  return fake;
};

// ------------------------------------------------------------------ webhook

Deno.test('webhook: a request without a signature is refused', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store, subscriptions: new FakeSubscriptions() });
  const response = await handle(new Request('http://localhost/', { method: 'POST', body: '{}' }));
  assert.equal(response.status, 400);
  assert.deepEqual(store.claimed, []);
});

Deno.test('webhook: a wrong signature is refused and nothing is recorded', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store, subscriptions: new FakeSubscriptions() });
  const response = await handle(
    await signed(event('evt_1', 'invoice.paid', paidInvoice()), { secret: 'whsec_wrong' }),
  );
  assert.equal(response.status, 400);
  assert.deepEqual(store.periods, []);
  assert.deepEqual(store.claimed, []);
});

Deno.test('webhook: an old message is refused', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store, subscriptions: new FakeSubscriptions() });
  const anHourAgo = Math.floor(Date.now() / 1000) - 3600;
  const response = await handle(
    await signed(event('evt_1', 'invoice.paid', paidInvoice()), { timestamp: anHourAgo }),
  );
  assert.equal(response.status, 400);
  assert.deepEqual(store.periods, []);
});

Deno.test('webhook: only POST is accepted', async () => {
  const handle = makeWebhookHandler({ verify, store: new FakeStore(), subscriptions: new FakeSubscriptions() });
  const response = await handle(new Request('http://localhost/', { method: 'GET' }));
  assert.equal(response.status, 405);
});

Deno.test('webhook: a paid invoice records one period in dirhams', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store, subscriptions: new FakeSubscriptions() });
  const response = await handle(await signed(event('evt_1', 'invoice.paid', paidInvoice())));
  assert.equal(response.status, 200);
  assert.deepEqual(store.periods, [{
    customer: 'cus_1',
    subscription: 'sub_1',
    invoice: 'in_1',
    price: 'price_1',
    periodStart: new Date(1798761600 * 1000),
    periodEnd: new Date(1801440000 * 1000),
    amountAed: 299,
    taxAed: 14.24,
  }]);
  assert.deepEqual(store.claimed, ['evt_1']);
});

Deno.test('webhook: an event already handled is skipped', async () => {
  const store = new FakeStore();
  store.seen.add('evt_1');
  const handle = makeWebhookHandler({ verify, store, subscriptions: new FakeSubscriptions() });
  const response = await handle(await signed(event('evt_1', 'invoice.paid', paidInvoice())));
  assert.equal(response.status, 200);
  assert.deepEqual(store.periods, []);
});

Deno.test('webhook: a failure is not marked handled, so Stripe retries', async () => {
  const store = new FakeStore();
  store.fail = true;
  const handle = makeWebhookHandler({ verify, store, subscriptions: new FakeSubscriptions() });
  const response = await handle(await signed(event('evt_1', 'invoice.paid', paidInvoice())));
  assert.equal(response.status, 500);
  assert.deepEqual(store.claimed, []);
  assert.equal((await response.text()).includes('database unavailable'), false);
});

Deno.test('webhook: an invoice in another currency is not recorded', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store, subscriptions: new FakeSubscriptions() });
  const response = await handle(
    await signed(event('evt_1', 'invoice.paid', paidInvoice({ currency: 'usd' }))),
  );
  assert.equal(response.status, 500);
  assert.deepEqual(store.periods, []);
  assert.deepEqual(store.claimed, []);
});

Deno.test('webhook: an invoice without a subscription is ignored', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store, subscriptions: new FakeSubscriptions() });
  const response = await handle(
    await signed(event('evt_1', 'invoice.paid', paidInvoice({ parent: null }))),
  );
  assert.equal(response.status, 200);
  assert.deepEqual(store.periods, []);
  assert.deepEqual(store.claimed, ['evt_1']);
});

Deno.test('webhook: a completed checkout links the subscription', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store, subscriptions: new FakeSubscriptions() });
  const response = await handle(await signed(event('evt_1', 'checkout.session.completed', {
    id: 'cs_1',
    object: 'checkout.session',
    mode: 'subscription',
    client_reference_id: 'member-1',
    customer: 'cus_1',
    subscription: 'sub_1',
  })));
  assert.equal(response.status, 200);
  assert.deepEqual(store.links, [['member-1', 'cus_1', 'sub_1']]);
});

Deno.test('webhook: a subscription change records the status', async () => {
  const store = new FakeStore();
  const subscriptions = subscriptionsNow(subscription('active', { cancel_at_period_end: true }));
  const handle = makeWebhookHandler({ verify, store, subscriptions });
  const response = await handle(await signed(event(
    'evt_1',
    'customer.subscription.updated',
    subscription('active', { cancel_at_period_end: true }),
  )));
  assert.equal(response.status, 200);
  assert.deepEqual(subscriptions.asked, ['sub_1']);
  assert.deepEqual(store.statuses, [{
    customer: 'cus_1',
    subscription: 'sub_1',
    status: 'active',
    cancelAtPeriodEnd: true,
    currentPeriodEnd: new Date(1801440000 * 1000),
  }]);
});

Deno.test('webhook: a deleted subscription is recorded as cancelled', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({
    verify,
    store,
    subscriptions: subscriptionsNow(subscription('canceled')),
  });
  await handle(await signed(event('evt_1', 'customer.subscription.deleted', subscription('canceled'))));
  assert.equal(store.statuses[0].status, 'canceled');
});

Deno.test("webhook: a late message cannot undo a newer status: Stripe's current one is saved", async () => {
  const store = new FakeStore();
  // Stripe has since cancelled it; the "active" message arrives late.
  const subscriptions = subscriptionsNow(subscription('canceled'));
  const handle = makeWebhookHandler({ verify, store, subscriptions });
  const response = await handle(
    await signed(event('evt_old', 'customer.subscription.updated', subscription('active'))),
  );
  assert.equal(response.status, 200);
  assert.equal(store.statuses.length, 1);
  assert.equal(store.statuses[0].status, 'canceled');
});

Deno.test('webhook: if Stripe cannot be asked, nothing is saved and Stripe retries', async () => {
  const store = new FakeStore();
  const subscriptions = new FakeSubscriptions();
  subscriptions.error = Object.assign(new Error('connection'), { code: 'api_connection_error' });
  const handle = makeWebhookHandler({ verify, store, subscriptions });
  const response = await handle(
    await signed(event('evt_1', 'customer.subscription.updated', subscription('active'))),
  );
  assert.equal(response.status, 500);
  assert.deepEqual(store.statuses, []);
  assert.deepEqual(store.claimed, []);
});

Deno.test('webhook: a subscription Stripe no longer has is recorded as cancelled', async () => {
  const store = new FakeStore();
  const subscriptions = new FakeSubscriptions();
  subscriptions.error = Object.assign(new Error('missing'), { code: 'resource_missing' });
  const handle = makeWebhookHandler({ verify, store, subscriptions });
  const response = await handle(
    await signed(event('evt_1', 'customer.subscription.updated', subscription('active'))),
  );
  assert.equal(response.status, 200);
  assert.deepEqual(store.statuses, [{
    customer: 'cus_1',
    subscription: 'sub_1',
    status: 'canceled',
    cancelAtPeriodEnd: false,
    currentPeriodEnd: null,
  }]);
});

Deno.test('webhook: other events are acknowledged and change nothing', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store, subscriptions: new FakeSubscriptions() });
  const response = await handle(await signed(event('evt_1', 'customer.created', { id: 'cus_1' })));
  assert.equal(response.status, 200);
  assert.deepEqual(store.periods, []);
  assert.deepEqual(store.statuses, []);
  assert.deepEqual(store.claimed, ['evt_1']);
});

Deno.test("Stripe's statuses map onto ours", () => {
  assert.equal(mapStatus('active'), 'active');
  assert.equal(mapStatus('trialing'), 'active');
  assert.equal(mapStatus('past_due'), 'past_due');
  assert.equal(mapStatus('unpaid'), 'past_due');
  assert.equal(mapStatus('paused'), 'past_due');
  assert.equal(mapStatus('incomplete'), 'incomplete');
  assert.equal(mapStatus('incomplete_expired'), 'canceled');
  assert.equal(mapStatus('canceled'), 'canceled');
  assert.equal(mapStatus('something_new'), 'incomplete');
});

// ----------------------------------------------------------------- checkout

const post = (path: string) => new Request(`http://localhost/${path}`, { method: 'POST' });
const signedIn = () => Promise.resolve('member-1');
const signedOut = () => Promise.resolve(null);
const returnUrl = 'https://gymroam.test/payment';

Deno.test('checkout: a signed-out caller is refused', async () => {
  const stripe = new FakeStripe();
  const handle = makeCheckoutHandler({ auth: signedOut, store: new FakeStore(), stripe, returnUrl });
  assert.equal((await handle(post('create-checkout-session'))).status, 401);
  assert.deepEqual(stripe.sessions, []);
});

Deno.test('checkout: a member already paying is refused', async () => {
  const store = new FakeStore();
  store.state = { closing: false, consentNeeded: false, billingStatus: 'active', subscriptionId: 'sub_1', extraSubscriptionIds: [] };
  const stripe = new FakeStripe();
  const handle = makeCheckoutHandler({ auth: signedIn, store, stripe, returnUrl });
  const response = await handle(post('create-checkout-session'));
  assert.equal(response.status, 409);
  assert.deepEqual(await response.json(), { error: 'already_paying' });
  assert.deepEqual(stripe.sessions, []);
});

Deno.test('checkout: a member who has not agreed to the current consent cannot join', async () => {
  const store = new FakeStore();
  store.state = { closing: false, consentNeeded: true, billingStatus: null, subscriptionId: null, extraSubscriptionIds: [] };
  const stripe = new FakeStripe();
  const handle = makeCheckoutHandler({ auth: signedIn, store, stripe, returnUrl });
  const response = await handle(post('create-checkout-session'));
  assert.equal(response.status, 403);
  assert.deepEqual(await response.json(), { error: 'consent_required' });
  assert.deepEqual(stripe.sessions, []);
  assert.deepEqual(stripe.createdCustomers, []);
});

Deno.test('checkout: an account being deleted cannot join', async () => {
  const store = new FakeStore();
  store.state = { closing: true, consentNeeded: false, billingStatus: null, subscriptionId: null, extraSubscriptionIds: [] };
  const handle = makeCheckoutHandler({ auth: signedIn, store, stripe: new FakeStripe(), returnUrl });
  assert.equal((await handle(post('create-checkout-session'))).status, 403);
});

Deno.test('checkout: without a plan on sale with a Stripe price, nothing starts', async () => {
  const store = new FakeStore();
  store.priceId = null;
  const stripe = new FakeStripe();
  const handle = makeCheckoutHandler({ auth: signedIn, store, stripe, returnUrl });
  const response = await handle(post('create-checkout-session'));
  assert.equal(response.status, 503);
  assert.deepEqual(stripe.createdCustomers, []);
});

Deno.test('checkout: a new member gets a customer, linked before payment, and a link', async () => {
  const store = new FakeStore();
  const stripe = new FakeStripe();
  const handle = makeCheckoutHandler({ auth: signedIn, store, stripe, returnUrl });
  const response = await handle(post('create-checkout-session'));
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { url: 'https://checkout.stripe.test/s/1' });
  assert.deepEqual(stripe.createdCustomers, [{ metadata: { member_id: 'member-1' } }]);
  assert.deepEqual(store.links, [['member-1', 'cus_new', null]]);
  assert.deepEqual(stripe.sessions, [{
    mode: 'subscription',
    customer: 'cus_new',
    client_reference_id: 'member-1',
    line_items: [{ price: 'price_1', quantity: 1 }],
    success_url: `${returnUrl}?checkout=done`,
    cancel_url: `${returnUrl}?checkout=cancelled`,
  }]);
});

Deno.test('checkout: an existing customer is reused', async () => {
  const store = new FakeStore();
  store.customers.set('member-1', 'cus_old');
  const stripe = new FakeStripe();
  const handle = makeCheckoutHandler({ auth: signedIn, store, stripe, returnUrl });
  await handle(post('create-checkout-session'));
  assert.deepEqual(stripe.createdCustomers, []);
  assert.equal(stripe.sessions[0].customer, 'cus_old');
});

// ------------------------------------------------------------------- portal

Deno.test('portal: a signed-out caller is refused', async () => {
  const handle = makePortalHandler({ auth: signedOut, store: new FakeStore(), stripe: new FakeStripe(), returnUrl });
  assert.equal((await handle(post('create-portal-session'))).status, 401);
});

Deno.test('portal: a member who never paid has no billing page', async () => {
  const handle = makePortalHandler({ auth: signedIn, store: new FakeStore(), stripe: new FakeStripe(), returnUrl });
  const response = await handle(post('create-portal-session'));
  assert.equal(response.status, 404);
  assert.deepEqual(await response.json(), { error: 'no_billing' });
});

Deno.test("portal: a paying member gets a link to Stripe's billing page", async () => {
  const store = new FakeStore();
  store.customers.set('member-1', 'cus_1');
  const stripe = new FakeStripe();
  const handle = makePortalHandler({ auth: signedIn, store, stripe, returnUrl });
  const response = await handle(post('create-portal-session'));
  assert.deepEqual(await response.json(), { url: 'https://billing.stripe.test/p/1' });
  assert.deepEqual(stripe.portals, [{ customer: 'cus_1', return_url: returnUrl }]);
});

// ------------------------------------------------------------------- cancel

Deno.test('cancel: a signed-out caller is refused', async () => {
  const handle = makeCancelHandler({ auth: signedOut, store: new FakeStore(), stripe: new FakeStripe() });
  assert.equal((await handle(post('cancel-billing'))).status, 401);
});

Deno.test('cancel: with no subscription there is nothing to stop', async () => {
  const stripe = new FakeStripe();
  const handle = makeCancelHandler({ auth: signedIn, store: new FakeStore(), stripe });
  const response = await handle(post('cancel-billing'));
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { cancelled: false });
  assert.deepEqual(stripe.updates, []);
});

Deno.test('cancel: the subscription stops at the end of the paid period', async () => {
  const store = new FakeStore();
  store.state = { closing: true, consentNeeded: false, billingStatus: 'active', subscriptionId: 'sub_1', extraSubscriptionIds: [] };
  const stripe = new FakeStripe();
  const handle = makeCancelHandler({ auth: signedIn, store, stripe });
  const response = await handle(post('cancel-billing'));
  assert.deepEqual(await response.json(), { cancelled: true });
  assert.deepEqual(stripe.updates, [['sub_1', { cancel_at_period_end: true }]]);
});

Deno.test('cancel: one that fails does not leave the others on, and is reported', async () => {
  const store = new FakeStore();
  store.state = {
    closing: true,
    consentNeeded: false,
    billingStatus: 'active',
    subscriptionId: 'sub_broken',
    extraSubscriptionIds: ['sub_2'],
  };
  const stripe = new FakeStripe();
  const handle = makeCancelHandler({ auth: signedIn, store, stripe });
  await assert.rejects(handle(post('cancel-billing')), /stripe down/);
  assert.deepEqual(stripe.updates.map(([id]) => id), ['sub_broken', 'sub_2']);
});

// -------------------------------------------------------------------- stop
// An erased member's renewal is cancelled by the server, not the app.

const stopSecret = 'stop_test_made_up_secret';

class FakeStopStore implements StopStore {
  waiting: { id: string; subscriptionId: string }[] = [];
  marks: [string, string | null][] = [];
  failRead = false;
  failMarkFor: string | null = null;
  asked: number[] = [];

  nextStops(limit: number) {
    this.asked.push(limit);
    if (this.failRead) return Promise.reject(new Error('database unavailable'));
    return Promise.resolve(this.waiting);
  }
  markStop(id: string, error: string | null) {
    if (id === this.failMarkFor) return Promise.reject(new Error('database unavailable'));
    this.marks.push([id, error]);
    return Promise.resolve();
  }
}

class FakeStopStripe implements StopStripe {
  cancelled: string[] = [];
  failFor = new Map<string, unknown>();

  cancelSubscription(id: string) {
    this.cancelled.push(id);
    const failure = this.failFor.get(id);
    return failure ? Promise.reject(failure) : Promise.resolve();
  }
}

const stopRequest = (headers: Record<string, string> = { 'x-billing-stop-secret': stopSecret }, method = 'POST') =>
  new Request('http://localhost/stop-erased-billing', { method, headers });

const stopHandler = (store: StopStore, stripe: StopStripe, secret = stopSecret) =>
  makeStopHandler({ secret, store, stripe });

Deno.test('stop: a request without the secret is refused and touches nothing', async () => {
  const store = new FakeStopStore();
  store.waiting = [{ id: 's1', subscriptionId: 'sub_1' }];
  const stripe = new FakeStopStripe();
  const response = await stopHandler(store, stripe)(stopRequest({}));
  assert.equal(response.status, 401);
  assert.deepEqual(store.asked, []);
  assert.deepEqual(stripe.cancelled, []);
});

Deno.test('stop: a wrong secret is refused and touches nothing', async () => {
  const store = new FakeStopStore();
  const stripe = new FakeStopStripe();
  const response = await stopHandler(store, stripe)(stopRequest({ 'x-billing-stop-secret': 'not-it' }));
  assert.equal(response.status, 401);
  assert.deepEqual(store.asked, []);
  assert.deepEqual(stripe.cancelled, []);
});

Deno.test('stop: with no secret configured, every request is refused', async () => {
  const response = await stopHandler(new FakeStopStore(), new FakeStopStripe(), '')(
    stopRequest({ 'x-billing-stop-secret': '' }),
  );
  assert.equal(response.status, 401);
});

Deno.test('stop: only POST is accepted', async () => {
  const response = await stopHandler(new FakeStopStore(), new FakeStopStripe())(stopRequest(undefined, 'GET'));
  assert.equal(response.status, 405);
});

Deno.test('stop: nothing waiting means nothing to do', async () => {
  const stripe = new FakeStopStripe();
  const response = await stopHandler(new FakeStopStore(), stripe)(stopRequest());
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { stopped: 0, failed: 0 });
  assert.deepEqual(stripe.cancelled, []);
});

Deno.test('stop: each waiting subscription is cancelled and marked done', async () => {
  const store = new FakeStopStore();
  store.waiting = [{ id: 's1', subscriptionId: 'sub_1' }, { id: 's2', subscriptionId: 'sub_2' }];
  const stripe = new FakeStopStripe();
  const response = await stopHandler(store, stripe)(stopRequest());
  assert.equal(response.status, 200);
  assert.deepEqual(stripe.cancelled, ['sub_1', 'sub_2']);
  assert.deepEqual(store.marks, [['s1', null], ['s2', null]]);
  const body = await response.json();
  assert.deepEqual(body, { stopped: 2, failed: 0 });
});

Deno.test('stop: a Stripe failure is recorded with its code, and the rest still run', async () => {
  const store = new FakeStopStore();
  store.waiting = [{ id: 's1', subscriptionId: 'sub_1' }, { id: 's2', subscriptionId: 'sub_2' }];
  const stripe = new FakeStopStripe();
  stripe.failFor.set('sub_1', Object.assign(new Error('Customer jane@example.test is rate limited'), { code: 'rate_limit' }));
  const response = await stopHandler(store, stripe)(stopRequest());
  assert.deepEqual(await response.json(), { stopped: 1, failed: 1 });
  assert.deepEqual(store.marks, [['s1', 'rate_limit'], ['s2', null]]);
});

Deno.test('stop: a failure without a code is recorded as a general Stripe error, never its text', async () => {
  const store = new FakeStopStore();
  store.waiting = [{ id: 's1', subscriptionId: 'sub_1' }];
  const stripe = new FakeStopStripe();
  stripe.failFor.set('sub_1', new Error('network down for jane@example.test'));
  await stopHandler(store, stripe)(stopRequest());
  assert.deepEqual(store.marks, [['s1', 'stripe_error']]);
});

Deno.test('stop: if recording one result fails, the others are still cancelled and it is counted', async () => {
  const store = new FakeStopStore();
  store.waiting = [{ id: 's1', subscriptionId: 'sub_1' }, { id: 's2', subscriptionId: 'sub_2' }];
  store.failMarkFor = 's1';
  const stripe = new FakeStopStripe();
  const response = await stopHandler(store, stripe)(stopRequest());
  assert.deepEqual(stripe.cancelled, ['sub_1', 'sub_2']);
  assert.deepEqual(await response.json(), { stopped: 1, failed: 1 });
});

Deno.test('stop: the list unavailable gives a general error and cancels nothing', async () => {
  const store = new FakeStopStore();
  store.failRead = true;
  const stripe = new FakeStopStripe();
  const response = await stopHandler(store, stripe)(stopRequest());
  assert.equal(response.status, 500);
  assert.deepEqual(await response.json(), { error: 'unavailable' });
  assert.deepEqual(stripe.cancelled, []);
});

Deno.test('stop: the answer never contains a Stripe id', async () => {
  const store = new FakeStopStore();
  store.waiting = [{ id: 's1', subscriptionId: 'sub_secret_1' }];
  const response = await stopHandler(store, new FakeStopStripe())(stopRequest());
  assert.ok(!(await response.text()).includes('sub_'));
});

Deno.test('stop: asks for a bounded batch', async () => {
  const store = new FakeStopStore();
  await stopHandler(store, new FakeStopStripe())(stopRequest());
  assert.deepEqual(store.asked, [20]);
});

Deno.test('stop: a subscription Stripe no longer has counts as already stopped', () => {
  assert.equal(isAlreadyGone({ code: 'resource_missing' }), true);
  assert.equal(isAlreadyGone(Object.assign(new Error('No such subscription'), { code: 'resource_missing' })), true);
  assert.equal(isAlreadyGone({ code: 'rate_limit' }), false);
  assert.equal(isAlreadyGone(new Error('boom')), false);
  assert.equal(isAlreadyGone(null), false);
  assert.equal(isAlreadyGone('resource_missing'), false);
});
