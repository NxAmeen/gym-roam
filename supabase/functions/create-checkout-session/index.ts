// POST, signed-in member: returns a Stripe Checkout link for the plan on sale.
import { makeCheckoutHandler } from '../_shared/billing.ts';
import { env, serviceClient, stripeApi, stripeClient, supabaseAuth, supabaseStore } from '../_shared/live.ts';

const client = serviceClient();

Deno.serve(
  makeCheckoutHandler({
    auth: supabaseAuth(client),
    store: supabaseStore(client),
    stripe: stripeApi(stripeClient()),
    returnUrl: env('PAYMENT_RETURN_URL'),
  }),
);
