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
  type StripeApi,
  makeCancelHandler,
  makeCheckoutHandler,
  makePortalHandler,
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
  state: MemberState = { closing: false, billingStatus: null, subscriptionId: null };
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
  updateSubscription(id: string, params: Record<string, unknown>) {
    this.updates.push([id, params]);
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

// ------------------------------------------------------------------ webhook

Deno.test('webhook: a request without a signature is refused', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store });
  const response = await handle(new Request('http://localhost/', { method: 'POST', body: '{}' }));
  assert.equal(response.status, 400);
  assert.deepEqual(store.claimed, []);
});

Deno.test('webhook: a wrong signature is refused and nothing is recorded', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store });
  const response = await handle(
    await signed(event('evt_1', 'invoice.paid', paidInvoice()), { secret: 'whsec_wrong' }),
  );
  assert.equal(response.status, 400);
  assert.deepEqual(store.periods, []);
  assert.deepEqual(store.claimed, []);
});

Deno.test('webhook: an old message is refused', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store });
  const anHourAgo = Math.floor(Date.now() / 1000) - 3600;
  const response = await handle(
    await signed(event('evt_1', 'invoice.paid', paidInvoice()), { timestamp: anHourAgo }),
  );
  assert.equal(response.status, 400);
  assert.deepEqual(store.periods, []);
});

Deno.test('webhook: only POST is accepted', async () => {
  const handle = makeWebhookHandler({ verify, store: new FakeStore() });
  const response = await handle(new Request('http://localhost/', { method: 'GET' }));
  assert.equal(response.status, 405);
});

Deno.test('webhook: a paid invoice records one period in dirhams', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store });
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
  const handle = makeWebhookHandler({ verify, store });
  const response = await handle(await signed(event('evt_1', 'invoice.paid', paidInvoice())));
  assert.equal(response.status, 200);
  assert.deepEqual(store.periods, []);
});

Deno.test('webhook: a failure is not marked handled, so Stripe retries', async () => {
  const store = new FakeStore();
  store.fail = true;
  const handle = makeWebhookHandler({ verify, store });
  const response = await handle(await signed(event('evt_1', 'invoice.paid', paidInvoice())));
  assert.equal(response.status, 500);
  assert.deepEqual(store.claimed, []);
  assert.equal((await response.text()).includes('database unavailable'), false);
});

Deno.test('webhook: an invoice in another currency is not recorded', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store });
  const response = await handle(
    await signed(event('evt_1', 'invoice.paid', paidInvoice({ currency: 'usd' }))),
  );
  assert.equal(response.status, 500);
  assert.deepEqual(store.periods, []);
  assert.deepEqual(store.claimed, []);
});

Deno.test('webhook: an invoice without a subscription is ignored', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store });
  const response = await handle(
    await signed(event('evt_1', 'invoice.paid', paidInvoice({ parent: null }))),
  );
  assert.equal(response.status, 200);
  assert.deepEqual(store.periods, []);
  assert.deepEqual(store.claimed, ['evt_1']);
});

Deno.test('webhook: a completed checkout links the subscription', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store });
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
  const handle = makeWebhookHandler({ verify, store });
  const response = await handle(await signed(event(
    'evt_1',
    'customer.subscription.updated',
    subscription('active', { cancel_at_period_end: true }),
  )));
  assert.equal(response.status, 200);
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
  const handle = makeWebhookHandler({ verify, store });
  await handle(await signed(event('evt_1', 'customer.subscription.deleted', subscription('canceled'))));
  assert.equal(store.statuses[0].status, 'canceled');
});

Deno.test('webhook: other events are acknowledged and change nothing', async () => {
  const store = new FakeStore();
  const handle = makeWebhookHandler({ verify, store });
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
  store.state = { closing: false, billingStatus: 'active', subscriptionId: 'sub_1' };
  const stripe = new FakeStripe();
  const handle = makeCheckoutHandler({ auth: signedIn, store, stripe, returnUrl });
  const response = await handle(post('create-checkout-session'));
  assert.equal(response.status, 409);
  assert.deepEqual(await response.json(), { error: 'already_paying' });
  assert.deepEqual(stripe.sessions, []);
});

Deno.test('checkout: an account being deleted cannot join', async () => {
  const store = new FakeStore();
  store.state = { closing: true, billingStatus: null, subscriptionId: null };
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
  store.state = { closing: true, billingStatus: 'active', subscriptionId: 'sub_1' };
  const stripe = new FakeStripe();
  const handle = makeCancelHandler({ auth: signedIn, store, stripe });
  const response = await handle(post('cancel-billing'));
  assert.deepEqual(await response.json(), { cancelled: true });
  assert.deepEqual(stripe.updates, [['sub_1', { cancel_at_period_end: true }]]);
});
