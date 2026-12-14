// POST from Stripe only. Stripe sends no Supabase sign-in, so this function is
// deployed without the gateway's sign-in check; Stripe's signature, checked
// first, is what makes a request trusted.
import { makeVerifier, makeWebhookHandler } from '../_shared/billing.ts';
import { cryptoProvider, env, serviceClient, stripeClient, supabaseStore } from '../_shared/live.ts';

Deno.serve(
  makeWebhookHandler({
    verify: makeVerifier(stripeClient(), env('STRIPE_WEBHOOK_SECRET'), cryptoProvider),
    store: supabaseStore(serviceClient()),
  }),
);
