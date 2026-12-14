// POST, signed-in member asking to delete their account: stops further charges.
// Access runs to the end of the period already paid.
import { makeCancelHandler } from '../_shared/billing.ts';
import { serviceClient, stripeApi, stripeClient, supabaseAuth, supabaseStore } from '../_shared/live.ts';

const client = serviceClient();

Deno.serve(
  makeCancelHandler({
    auth: supabaseAuth(client),
    store: supabaseStore(client),
    stripe: stripeApi(stripeClient()),
  }),
);
