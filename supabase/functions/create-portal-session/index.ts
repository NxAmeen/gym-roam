// POST, signed-in member: returns a link to Stripe's billing page, where they
// update their card or cancel.
import { makePortalHandler } from '../_shared/billing.ts';
import { env, serviceClient, stripeApi, stripeClient, supabaseAuth, supabaseStore } from '../_shared/live.ts';

const client = serviceClient();

Deno.serve(
  makePortalHandler({
    auth: supabaseAuth(client),
    store: supabaseStore(client),
    stripe: stripeApi(stripeClient()),
    returnUrl: env('PAYMENT_RETURN_URL'),
  }),
);
