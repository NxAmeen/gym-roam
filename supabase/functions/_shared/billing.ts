// The billing rules behind the four Stripe Edge Functions (ADR-004), kept free
// of network calls so they can be tested. Each function's index.ts plugs in
// the real Stripe client and database (see ./live.ts).
//
// Field names follow Stripe API version 2026-11-18.endive (stripe 23.3.0):
// an invoice's subscription is under parent.subscription_details, a line's
// price under pricing.price_details, and a subscription's period end on its
// items.
import type Stripe from 'stripe';

export type BillingStatus = 'incomplete' | 'active' | 'past_due' | 'canceled';

export interface PaidPeriod {
  customer: string;
  subscription: string;
  invoice: string;
  price: string;
  periodStart: Date;
  periodEnd: Date;
  amountAed: number;
  taxAed: number;
}

export interface StatusUpdate {
  customer: string;
  subscription: string;
  status: BillingStatus;
  cancelAtPeriodEnd: boolean;
  currentPeriodEnd: Date | null;
}

export interface MemberState {
  /** The member has asked to delete their account. */
  closing: boolean;
  /** The member has not agreed to the current consent wording. */
  consentNeeded: boolean;
  billingStatus: BillingStatus | null;
  subscriptionId: string | null;
  /** Other subscriptions still being charged. Normally none. */
  extraSubscriptionIds: string[];
}

/** The database side. Backed by the billing_* functions (service role only). */
export interface BillingStore {
  eventSeen(eventId: string): Promise<boolean>;
  claimEvent(eventId: string, type: string): Promise<void>;
  customerFor(member: string): Promise<string | null>;
  link(member: string, customer: string, subscription: string | null): Promise<void>;
  recordPaidPeriod(period: PaidPeriod): Promise<void>;
  setStatus(update: StatusUpdate): Promise<void>;
  /** The Stripe price of the plan on sale, or null when none is set. */
  activePriceId(): Promise<string | null>;
  memberState(member: string): Promise<MemberState>;
}

/** The few Stripe calls the functions make. */
export interface StripeApi {
  createCustomer(params: { metadata: Record<string, string> }): Promise<{ id: string }>;
  createCheckoutSession(params: {
    mode: 'subscription';
    customer: string;
    client_reference_id: string;
    line_items: { price: string; quantity: number }[];
    success_url: string;
    cancel_url: string;
  }): Promise<{ url: string | null }>;
  createPortalSession(params: { customer: string; return_url: string }): Promise<{ url: string }>;
  updateSubscription(id: string, params: { cancel_at_period_end: boolean }): Promise<void>;
  /** Whether Stripe is charging this customer now, even if no message has arrived yet. */
  hasLiveSubscription(customer: string): Promise<boolean>;
  /** Closes payment pages still open for this customer, so only the newest can be paid. */
  expireOpenCheckouts(customer: string): Promise<void>;
}

/**
 * Stripe's current copy of a subscription. Stripe does not send its messages
 * in order, so the webhook saves what Stripe says now, not what a message says.
 */
export interface SubscriptionSource {
  retrieveSubscription(id: string): Promise<Stripe.Subscription>;
}

/** Checks Stripe's signature and age, and returns the event. Throws if either fails. */
export type Verifier = (body: string, signature: string) => Promise<Stripe.Event>;

/** The signed-in member's id from the request, or null. */
export type Auth = (request: Request) => Promise<string | null>;

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json' },
  });

export function makeVerifier(
  stripe: Stripe,
  webhookSecret: string,
  cryptoProvider: Stripe.CryptoProvider,
): Verifier {
  // Stripe's default tolerance: messages older than five minutes are refused.
  return (body, signature) =>
    stripe.webhooks.constructEventAsync(body, signature, webhookSecret, undefined, cryptoProvider);
}

/** Stripe has more statuses than we need. Unknown ones give no access. */
export function mapStatus(status: string): BillingStatus {
  switch (status) {
    case 'active':
    case 'trialing':
      return 'active';
    case 'past_due':
    case 'unpaid':
    case 'paused':
      return 'past_due';
    case 'canceled':
    case 'incomplete_expired':
      return 'canceled';
    default:
      return 'incomplete';
  }
}

const idOf = (value: string | { id: string } | null | undefined) =>
  value == null ? null : typeof value === 'string' ? value : value.id;

// Fils to dirhams, avoiding floating-point leftovers.
const toAed = (fils: number) => Math.round(fils) / 100;

/**
 * Saves a status. After an account is erased, Stripe still reports that its
 * subscription ended. We no longer know that customer and there is nothing to
 * save, so that is not a failure. A live subscription of an unknown customer is.
 */
async function saveStatus(store: BillingStore, update: StatusUpdate) {
  try {
    await store.setStatus(update);
  } catch (error) {
    const unknown = (error as Error).message === 'unknown_customer';
    if (!unknown || update.status !== 'canceled') throw error;
  }
}

async function handleEvent(
  event: Stripe.Event,
  store: BillingStore,
  subscriptions: SubscriptionSource,
) {
  switch (event.type) {
    case 'invoice.paid': {
      const invoice = event.data.object;
      const subscription = idOf(invoice.parent?.subscription_details?.subscription);
      // Only membership invoices make periods.
      if (!subscription) return;
      if (invoice.currency !== 'aed') throw new Error('unexpected_currency');
      const line = invoice.lines.data.find((item) => item.pricing?.price_details?.price);
      const price = idOf(line?.pricing?.price_details?.price);
      const customer = idOf(invoice.customer);
      if (!line || !price || !customer || !invoice.id) throw new Error('incomplete_invoice');
      const tax = (invoice.total_taxes ?? []).reduce((sum, item) => sum + item.amount, 0);
      await store.recordPaidPeriod({
        customer,
        subscription,
        invoice: invoice.id,
        price,
        periodStart: new Date(line.period.start * 1000),
        periodEnd: new Date(line.period.end * 1000),
        amountAed: toAed(invoice.amount_paid),
        taxAed: toAed(tax),
      });
      return;
    }
    case 'checkout.session.completed': {
      const session = event.data.object;
      const customer = idOf(session.customer);
      if (session.mode !== 'subscription' || !session.client_reference_id || !customer) return;
      await store.link(session.client_reference_id, customer, idOf(session.subscription));
      return;
    }
    case 'customer.subscription.created':
    case 'customer.subscription.updated':
    case 'customer.subscription.deleted': {
      // The message only says which subscription changed. A late message must
      // not undo a newer change, so save Stripe's current copy. If Stripe
      // cannot be asked, this throws and Stripe sends the message again.
      const sent = event.data.object;
      let latest: Stripe.Subscription;
      try {
        latest = await subscriptions.retrieveSubscription(sent.id);
      } catch (error) {
        if (!isAlreadyGone(error)) throw error;
        await saveStatus(store, {
          customer: idOf(sent.customer)!,
          subscription: sent.id,
          status: 'canceled',
          cancelAtPeriodEnd: false,
          currentPeriodEnd: null,
        });
        return;
      }
      const periodEnd = latest.items?.data?.[0]?.current_period_end;
      await saveStatus(store, {
        customer: idOf(latest.customer)!,
        subscription: latest.id,
        status: mapStatus(latest.status),
        cancelAtPeriodEnd: latest.cancel_at_period_end,
        currentPeriodEnd: periodEnd ? new Date(periodEnd * 1000) : null,
      });
      return;
    }
    default:
      // Other events are acknowledged and change nothing.
      return;
  }
}

export function makeWebhookHandler(deps: {
  verify: Verifier;
  store: BillingStore;
  subscriptions: SubscriptionSource;
}) {
  return async (request: Request): Promise<Response> => {
    if (request.method !== 'POST') return json(405, { error: 'method_not_allowed' });
    const signature = request.headers.get('stripe-signature');
    if (!signature) return json(400, { error: 'bad_signature' });

    let event: Stripe.Event;
    try {
      event = await deps.verify(await request.text(), signature);
    } catch {
      return json(400, { error: 'bad_signature' });
    }

    if (await deps.store.eventSeen(event.id)) return json(200, { received: true });
    try {
      await handleEvent(event, deps.store, deps.subscriptions);
    } catch (error) {
      // Not marked handled, so Stripe sends it again. Every step can safely
      // run twice. The reason is logged, never returned.
      console.error('stripe-webhook failed', event.type, event.id, (error as Error).message);
      return json(500, { error: 'not_processed' });
    }
    await deps.store.claimEvent(event.id, event.type);
    return json(200, { received: true });
  };
}

// ----------------------------------------------------------- member requests

export function makeCheckoutHandler(deps: {
  auth: Auth;
  store: BillingStore;
  stripe: StripeApi;
  returnUrl: string;
}) {
  return async (request: Request): Promise<Response> => {
    const member = await deps.auth(request);
    if (!member) return json(401, { error: 'not_signed_in' });

    const state = await deps.store.memberState(member);
    if (state.closing) return json(403, { error: 'account_closing' });
    // Joining waits until the member agrees to the current wording in the app.
    if (state.consentNeeded) return json(403, { error: 'consent_required' });
    if (state.billingStatus === 'active' || state.billingStatus === 'past_due') {
      return json(409, { error: 'already_paying' });
    }
    const price = await deps.store.activePriceId();
    if (!price) return json(503, { error: 'not_on_sale' });

    // The customer is linked before payment, so Stripe's payment message can
    // never arrive for a customer we do not know.
    let customer = await deps.store.customerFor(member);
    if (!customer) {
      const created = (await deps.stripe.createCustomer({ metadata: { member_id: member } })).id;
      await deps.store.link(member, created, null);
      // With two taps at once, the first customer saved is the one to use.
      customer = (await deps.store.customerFor(member)) ?? created;
    }

    // Paying twice would charge the member twice every month. Stripe knows of
    // a payment before its message reaches us, and an older page may be open.
    if (await deps.stripe.hasLiveSubscription(customer)) {
      return json(409, { error: 'already_paying' });
    }
    await deps.stripe.expireOpenCheckouts(customer);

    const session = await deps.stripe.createCheckoutSession({
      mode: 'subscription',
      customer,
      client_reference_id: member,
      line_items: [{ price, quantity: 1 }],
      success_url: `${deps.returnUrl}?checkout=done`,
      cancel_url: `${deps.returnUrl}?checkout=cancelled`,
    });
    if (!session.url) return json(502, { error: 'no_checkout_link' });
    return json(200, { url: session.url });
  };
}

export function makePortalHandler(deps: {
  auth: Auth;
  store: BillingStore;
  stripe: StripeApi;
  returnUrl: string;
}) {
  return async (request: Request): Promise<Response> => {
    const member = await deps.auth(request);
    if (!member) return json(401, { error: 'not_signed_in' });
    const customer = await deps.store.customerFor(member);
    if (!customer) return json(404, { error: 'no_billing' });
    const session = await deps.stripe.createPortalSession({ customer, return_url: deps.returnUrl });
    return json(200, { url: session.url });
  };
}

/**
 * For account deletion: no further charges. Access runs to the end of the
 * period already paid. Stripe then reports the change to the webhook.
 */
export function makeCancelHandler(deps: { auth: Auth; store: BillingStore; stripe: StripeApi }) {
  return async (request: Request): Promise<Response> => {
    const member = await deps.auth(request);
    if (!member) return json(401, { error: 'not_signed_in' });
    const state = await deps.store.memberState(member);
    const live = [...state.extraSubscriptionIds];
    if (state.subscriptionId && state.billingStatus !== 'canceled') live.unshift(state.subscriptionId);
    if (live.length === 0) return json(200, { cancelled: false });
    // Try every one, so a problem with the first does not leave the rest on.
    const results = await Promise.allSettled(
      live.map((id) => deps.stripe.updateSubscription(id, { cancel_at_period_end: true })),
    );
    const failed = results.find((result) => result.status === 'rejected');
    if (failed) throw failed.reason;
    return json(200, { cancelled: true });
  };
}

/** The stop list (database side). Backed by billing_next_stops and billing_mark_stop. */
export interface StopStore {
  nextStops(limit: number): Promise<{ id: string; subscriptionId: string }[]>;
  /** No error means Stripe has stopped it. Otherwise a short reason code. */
  markStop(id: string, error: string | null): Promise<void>;
}

/** Cancels a subscription at once. A subscription Stripe no longer has counts as done. */
export interface StopStripe {
  cancelSubscription(id: string): Promise<void>;
}

/** True when Stripe says the thing is already gone, so there is nothing left to cancel. */
export function isAlreadyGone(error: unknown): boolean {
  return typeof error === 'object' && error !== null &&
    (error as { code?: unknown }).code === 'resource_missing';
}

/** Compares two secrets without stopping at the first different character. */
async function sameSecret(given: string, expected: string): Promise<boolean> {
  const digest = async (text: string) =>
    new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text)));
  const [a, b] = await Promise.all([digest(given), digest(expected)]);
  let difference = 0;
  for (let i = 0; i < a.length; i++) difference |= a[i] ^ b[i];
  return difference === 0;
}

const STOP_BATCH = 20;

/**
 * For an erased member: cancels renewal at Stripe. Called every hour by the
 * database, with a shared secret. It answers with counts only, never Stripe
 * ids, and records only a short reason code when a try fails.
 */
export function makeStopHandler(deps: { secret: string; store: StopStore; stripe: StopStripe }) {
  return async (request: Request): Promise<Response> => {
    if (request.method !== 'POST') return json(405, { error: 'method_not_allowed' });
    const given = request.headers.get('x-billing-stop-secret') ?? '';
    if (!deps.secret || !(await sameSecret(given, deps.secret))) {
      return json(401, { error: 'not_allowed' });
    }

    let waiting: { id: string; subscriptionId: string }[];
    try {
      waiting = await deps.store.nextStops(STOP_BATCH);
    } catch {
      return json(500, { error: 'unavailable' });
    }

    let stopped = 0;
    let failed = 0;
    for (const entry of waiting) {
      try {
        let reason: string | null = null;
        try {
          await deps.stripe.cancelSubscription(entry.subscriptionId);
        } catch (error) {
          const code = (error as { code?: unknown } | null)?.code;
          reason = typeof code === 'string' && /^[a-z_]{1,60}$/.test(code) ? code : 'stripe_error';
        }
        await deps.store.markStop(entry.id, reason);
        if (reason === null) stopped++;
        else failed++;
      } catch {
        failed++;
      }
    }
    return json(200, { stopped, failed });
  };
}
