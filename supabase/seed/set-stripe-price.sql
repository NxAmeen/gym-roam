-- Links a plan to the Stripe price it is sold at (ADR-004). Run by hand by the
-- owner. Use a test-mode price locally and on staging; a live price only on
-- production, after the business is licensed. The change is audited.
--
-- Create the price in the Stripe dashboard first (monthly, AED), then run:
--   psql -v plan='Monthly, unlimited (sample price)' -v price=price_XXXX -f supabase/seed/set-stripe-price.sql
--
-- The price id is not a secret, but it must match the plan's price and
-- currency. Changing a price needs the owner's approval (CLAUDE.md, Section 10).

update public.plans
  set stripe_price_id = :'price'
  where name = :'plan';
