-- A member can have two Stripe subscriptions: an old one that ended and a new
-- one after rejoining, or, rarely, two live ones after paying twice. Stripe
-- sends old messages again for days, and any message used to replace the
-- subscription we had. A late one could hide the live subscription, so erasing
-- the member would stop the wrong one and Stripe would keep charging.
--
-- Now a live subscription is replaced only when it ends. Another live one is
-- kept beside it, so both are stopped when the member leaves.

alter table public.member_billing
  add column extra_subscription_ids text[] not null default '{}';

comment on column public.member_billing.extra_subscription_ids is
  'Other Stripe subscriptions still being charged. Normally empty: anything here means the member pays twice.';

-- Links a member to their Stripe customer. The first customer is kept, so two
-- taps on Join cannot leave a payment under a customer we do not know.
create or replace function public.billing_link(p_member uuid, p_customer text, p_subscription text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.member_billing (member_id, stripe_customer_id)
  values (p_member, p_customer)
  on conflict (member_id) do nothing;

  -- 'incomplete' until Stripe reports the new subscription's own status.
  update public.member_billing b
    set stripe_subscription_id = p_subscription,
        status = 'incomplete',
        cancel_at_period_end = false,
        current_period_end = null,
        updated_at = now()
    where b.member_id = p_member
      and b.stripe_customer_id = p_customer
      and p_subscription is not null
      and b.stripe_subscription_id is distinct from p_subscription
      and b.status not in ('active', 'past_due');
end;
$$;

create or replace function public.billing_record_paid_period(
  p_customer text,
  p_subscription text,
  p_invoice text,
  p_price text,
  p_period_start timestamptz,
  p_period_end timestamptz,
  p_amount_aed numeric,
  p_tax_aed numeric
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  paying_member uuid;
  paid_plan uuid;
begin
  -- An erased account has no billing row, so a late invoice gives no access.
  select b.member_id into paying_member
    from public.member_billing b where b.stripe_customer_id = p_customer;
  if paying_member is null then
    raise exception 'unknown_customer';
  end if;
  select p.id into paid_plan from public.plans p where p.stripe_price_id = p_price;
  if paid_plan is null then
    raise exception 'unknown_price';
  end if;

  insert into public.subscriptions (
    member_id, plan_id, status, period_start, period_end, amount_aed, tax_aed, stripe_invoice_id
  )
  values (
    paying_member, paid_plan, 'active', p_period_start, p_period_end, p_amount_aed, p_tax_aed, p_invoice
  )
  on conflict (stripe_invoice_id) do nothing;

  perform public.billing_link(paying_member, p_customer, p_subscription);
end;
$$;

create or replace function public.billing_set_status(
  p_customer text,
  p_subscription text,
  p_status text,
  p_cancel_at_period_end boolean,
  p_current_period_end timestamptz
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  b public.member_billing;
  live constant text[] := array['active', 'past_due'];
begin
  select * into b from public.member_billing m where m.stripe_customer_id = p_customer for update;
  if not found then
    raise exception 'unknown_customer';
  end if;

  if p_subscription is null
     or b.stripe_subscription_id is null
     or b.stripe_subscription_id = p_subscription
     or (p_status = any (live) and not b.status = any (live)) then
    if p_status = 'canceled' and cardinality(b.extra_subscription_ids) > 0 then
      -- This one ended, but another is still being charged: that one is now
      -- the member's. Its next message brings the exact dates.
      update public.member_billing m
        set stripe_subscription_id = b.extra_subscription_ids[1],
            extra_subscription_ids = b.extra_subscription_ids[2:],
            status = 'active',
            cancel_at_period_end = false,
            current_period_end = null,
            updated_at = now()
        where m.id = b.id;
    else
      update public.member_billing m
        set status = p_status,
            stripe_subscription_id = coalesce(p_subscription, b.stripe_subscription_id),
            extra_subscription_ids = array_remove(b.extra_subscription_ids, p_subscription),
            cancel_at_period_end = p_cancel_at_period_end,
            current_period_end = p_current_period_end,
            updated_at = now()
        where m.id = b.id;
    end if;
    return;
  end if;

  -- Another subscription than the member's own: keep it while it is live and
  -- will be charged again, and drop it otherwise.
  update public.member_billing m
    set extra_subscription_ids =
          array_remove(b.extra_subscription_ids, p_subscription)
          || case when p_status = any (live) and not p_cancel_at_period_end
                  then array[p_subscription] else '{}'::text[] end,
        updated_at = now()
    where m.id = b.id;
end;
$$;

-- As before, and every other live subscription is queued too.
create or replace function private.erase_billing()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.billing_stops (stripe_subscription_id)
  select b.stripe_subscription_id
    from public.member_billing b
    where b.member_id = old.id
      and b.stripe_subscription_id is not null
      and b.status <> 'canceled'
      and not b.cancel_at_period_end
  union
  select unnest(b.extra_subscription_ids)
    from public.member_billing b
    where b.member_id = old.id
  on conflict (stripe_subscription_id) do nothing;

  delete from public.member_billing where member_id = old.id;
  return null;
end;
$$;

-- The audit log never keeps Stripe ids (ADR-010), the new column included.
create or replace function private.write_audit_row()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  stripe_ids constant text[] :=
    array['stripe_customer_id', 'stripe_subscription_id', 'stripe_invoice_id', 'extra_subscription_ids'];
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
