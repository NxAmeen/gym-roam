// The real Stripe client and database behind the billing rules in billing.ts.
// Keys come only from environment variables (the secret manager in Supabase;
// supabase/functions/.env locally, which is never committed). Never log them.
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import Stripe from 'stripe';

import {
  type Auth,
  type BillingStatus,
  type BillingStore,
  isAlreadyGone,
  mapStatus,
  type StopStore,
  type StopStripe,
  type StripeApi,
  type SubscriptionSource,
} from './billing.ts';

export function env(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`missing_env ${name}`);
  return value;
}

/** Server-side only: the service role key never leaves Edge Functions. */
export function serviceClient(): SupabaseClient {
  return createClient(env('SUPABASE_URL'), env('SUPABASE_SERVICE_ROLE_KEY'), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

export function stripeClient(): Stripe {
  // The API version is the one this library version is built for.
  return new Stripe(env('STRIPE_SECRET_KEY'), { httpClient: Stripe.createFetchHttpClient() });
}

export const cryptoProvider = Stripe.createSubtleCryptoProvider();

/** The member signed in to the app, from the request's access token. */
export function supabaseAuth(client: SupabaseClient): Auth {
  return async (request) => {
    const header = request.headers.get('authorization') ?? '';
    const token = header.startsWith('Bearer ') ? header.slice('Bearer '.length) : '';
    if (!token) return null;
    const { data, error } = await client.auth.getUser(token);
    return error || !data.user ? null : data.user.id;
  };
}

function check<T>(result: { data: T; error: { message: string } | null }): T {
  if (result.error) throw new Error(result.error.message);
  return result.data;
}

export function supabaseStore(client: SupabaseClient): BillingStore {
  return {
    async eventSeen(eventId) {
      const row = check(
        await client.from('payment_events').select('id').eq('id', eventId).maybeSingle(),
      );
      return row !== null;
    },
    async claimEvent(eventId, type) {
      check(await client.rpc('billing_claim_event', { p_event_id: eventId, p_type: type }));
    },
    async customerFor(member) {
      return check(await client.rpc('billing_customer', { p_member: member })) as string | null;
    },
    async link(member, customer, subscription) {
      check(
        await client.rpc('billing_link', {
          p_member: member,
          p_customer: customer,
          p_subscription: subscription,
        }),
      );
    },
    async recordPaidPeriod(period) {
      check(
        await client.rpc('billing_record_paid_period', {
          p_customer: period.customer,
          p_subscription: period.subscription,
          p_invoice: period.invoice,
          p_price: period.price,
          p_period_start: period.periodStart.toISOString(),
          p_period_end: period.periodEnd.toISOString(),
          p_amount_aed: period.amountAed,
          p_tax_aed: period.taxAed,
        }),
      );
    },
    async setStatus(update) {
      check(
        await client.rpc('billing_set_status', {
          p_customer: update.customer,
          p_subscription: update.subscription,
          p_status: update.status,
          p_cancel_at_period_end: update.cancelAtPeriodEnd,
          p_current_period_end: update.currentPeriodEnd?.toISOString() ?? null,
        }),
      );
    },
    async activePriceId() {
      const row = check(
        await client
          .from('plans')
          .select('stripe_price_id')
          .eq('is_active', true)
          .not('stripe_price_id', 'is', null)
          .order('price', { ascending: true })
          .limit(1)
          .maybeSingle(),
      ) as { stripe_price_id: string } | null;
      return row?.stripe_price_id ?? null;
    },
    async memberState(member) {
      const profile = check(
        await client
          .from('members')
          .select('deletion_requested_at, deleted_at, consent_version')
          .eq('id', member)
          .maybeSingle(),
      ) as {
        deletion_requested_at: string | null;
        deleted_at: string | null;
        consent_version: string | null;
      } | null;
      const current = check(
        await client.from('consent_versions').select('version').eq('is_current', true).maybeSingle(),
      ) as { version: string } | null;
      const billing = check(
        await client
          .from('member_billing')
          .select('status, stripe_subscription_id, extra_subscription_ids')
          .eq('member_id', member)
          .maybeSingle(),
      ) as {
        status: BillingStatus;
        stripe_subscription_id: string | null;
        extra_subscription_ids: string[];
      } | null;
      return {
        // No profile, a deletion request or an erased account all count as closing.
        closing: !profile || profile.deletion_requested_at !== null || profile.deleted_at !== null,
        consentNeeded: !profile || !current || profile.consent_version !== current.version,
        billingStatus: billing?.status ?? null,
        subscriptionId: billing?.stripe_subscription_id ?? null,
        extraSubscriptionIds: billing?.extra_subscription_ids ?? [],
      };
    },
  };
}

export function stripeApi(stripe: Stripe): StripeApi {
  return {
    async createCustomer(params) {
      const customer = await stripe.customers.create(params);
      return { id: customer.id };
    },
    async createCheckoutSession(params) {
      const session = await stripe.checkout.sessions.create(params);
      return { url: session.url };
    },
    async createPortalSession(params) {
      const session = await stripe.billingPortal.sessions.create(params);
      return { url: session.url };
    },
    async updateSubscription(id, params) {
      await stripe.subscriptions.update(id, params);
    },
    async hasLiveSubscription(customer) {
      // Without a status, Stripe lists every subscription not yet cancelled.
      const { data } = await stripe.subscriptions.list({ customer, limit: 100 });
      return data.some((item) => ['active', 'past_due'].includes(mapStatus(item.status)));
    },
    async expireOpenCheckouts(customer) {
      const { data } = await stripe.checkout.sessions.list({ customer, status: 'open', limit: 100 });
      for (const session of data) await stripe.checkout.sessions.expire(session.id);
    },
  };
}

/** Stripe's current copy of a subscription, for the webhook. */
export function stripeSubscriptions(stripe: Stripe): SubscriptionSource {
  return {
    retrieveSubscription: (id) => stripe.subscriptions.retrieve(id),
  };
}

/** The stop list in the database. Service role only. */
export function supabaseStopStore(client: SupabaseClient): StopStore {
  return {
    async nextStops(limit) {
      const rows = check(await client.rpc('billing_next_stops', { p_limit: limit })) as
        | { id: string; stripe_subscription_id: string }[]
        | null;
      return (rows ?? []).map((row) => ({ id: row.id, subscriptionId: row.stripe_subscription_id }));
    },
    async markStop(id, error) {
      check(await client.rpc('billing_mark_stop', { p_id: id, p_error: error }));
    },
  };
}

/**
 * Cancels at once. The member is erased and has no access left, so there is no
 * paid time to run out. Nothing is refunded and no final invoice is made. A
 * subscription Stripe no longer has counts as done.
 */
export function stripeStopApi(stripe: Stripe): StopStripe {
  return {
    async cancelSubscription(id) {
      try {
        await stripe.subscriptions.cancel(id, { prorate: false, invoice_now: false });
      } catch (error) {
        if (!isAlreadyGone(error)) throw error;
      }
    },
  };
}
