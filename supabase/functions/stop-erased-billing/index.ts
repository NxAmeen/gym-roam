// POST, called every hour by the database with a shared secret: cancels the
// Stripe renewal of members whose accounts were erased (ADR-010).
// Deploy with --no-verify-jwt: the caller is the database, not a signed-in member.
import { makeStopHandler } from '../_shared/billing.ts';
import { env, serviceClient, stripeClient, stripeStopApi, supabaseStopStore } from '../_shared/live.ts';

const client = serviceClient();

Deno.serve(
  makeStopHandler({
    secret: env('BILLING_STOP_SECRET'),
    store: supabaseStopStore(client),
    stripe: stripeStopApi(stripeClient()),
  }),
);
