-- The audit log never keeps Stripe ids (ADR-010).
--
-- Audit copies of member_billing, subscriptions and billing_stops held Stripe
-- customer, subscription and invoice ids. The log is never cleared, so those
-- ids outlived an erased account, and Stripe still holds the person's name and
-- email. Changes are still logged; only these three fields are left out. The
-- ids stay where they are needed: on the period (for payouts) and on the stop
-- list (until Stripe confirms).

create or replace function private.write_audit_row()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  stripe_ids constant text[] :=
    array['stripe_customer_id', 'stripe_subscription_id', 'stripe_invoice_id'];
  old_row jsonb := case when tg_op = 'INSERT' then null else to_jsonb(old) - stripe_ids end;
  new_row jsonb := case when tg_op = 'DELETE' then null else to_jsonb(new) - stripe_ids end;
begin
  insert into public.audit_log (actor_id, action, entity, entity_id, before, after)
  values (
    auth.uid(), tg_op, tg_table_name,
    (coalesce(new_row, old_row) ->> 'id')::uuid,
    old_row, new_row
  );
  return null;
end;
$$;
revoke execute on function private.write_audit_row() from public, anon, authenticated;

-- One-time clean-up of rows written before this change. The audit log is
-- otherwise never edited; this removes only the three Stripe id fields.
update public.audit_log
  set before = before - array['stripe_customer_id', 'stripe_subscription_id', 'stripe_invoice_id'],
      after = after - array['stripe_customer_id', 'stripe_subscription_id', 'stripe_invoice_id']
  where before ?| array['stripe_customer_id', 'stripe_subscription_id', 'stripe_invoice_id']
     or after ?| array['stripe_customer_id', 'stripe_subscription_id', 'stripe_invoice_id'];
