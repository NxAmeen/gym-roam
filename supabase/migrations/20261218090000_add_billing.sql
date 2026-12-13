-- Billing with Stripe (ADR-004). Edge Functions, using the service role, are
-- the only callers of the billing_* functions: they record Stripe customers,
-- events and paid invoices. Each paid invoice adds one membership period to
-- subscriptions, so check-in and settlements work unchanged. Only Stripe ids
-- are stored, never card or bank details. A member reads only their own
-- billing status, never the ids.

-- Which Stripe price each plan is sold at. Not visible to members.
alter table public.plans add column stripe_price_id text unique;

-- One paid invoice makes one period, never two. The VAT part is kept apart so
-- it can be treated correctly once an accountant confirms (ADR-004).
alter table public.subscriptions
  add column stripe_invoice_id text unique,
  add column tax_aed numeric(10, 2) check (tax_aed >= 0);

create table public.member_billing (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null unique references public.members (id) on delete cascade,
  stripe_customer_id text not null unique,
  stripe_subscription_id text unique,
  status text not null default 'incomplete'
    check (status in ('incomplete', 'active', 'past_due', 'canceled')),
  cancel_at_period_end boolean not null default false,
  current_period_end timestamptz,
  updated_at timestamptz not null default now()
);

create trigger member_billing_audit
  after insert or update or delete on public.member_billing
  for each row execute function private.write_audit_row();

alter table public.member_billing enable row level security;
revoke all on public.member_billing from anon, authenticated;

-- Each Stripe event id once, so a repeated delivery changes nothing.
create table public.payment_events (
  id text primary key,
  type text not null,
  received_at timestamptz not null default now()
);

alter table public.payment_events enable row level security;
revoke all on public.payment_events from anon, authenticated;

-- ---------------------------------------------------------------- the server
-- True the first time an event is seen, false after that.
create function public.billing_claim_event(p_event_id text, p_type text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.payment_events (id, type) values (p_event_id, p_type)
  on conflict (id) do nothing;
  return found;
end;
$$;

create function public.billing_customer(p_member uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select b.stripe_customer_id from public.member_billing b where b.member_id = p_member;
$$;

-- Records which Stripe customer, and later subscription, is the member's.
-- A customer belongs to one member only.
create function public.billing_link(p_member uuid, p_customer text, p_subscription text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.member_billing (member_id, stripe_customer_id, stripe_subscription_id)
  values (p_member, p_customer, p_subscription)
  on conflict (member_id) do update
    set stripe_customer_id = excluded.stripe_customer_id,
        stripe_subscription_id = coalesce(excluded.stripe_subscription_id,
                                          public.member_billing.stripe_subscription_id),
        updated_at = now();
end;
$$;

-- One paid invoice: one active membership period with the amount and VAT
-- paid. The same invoice again adds nothing.
create function public.billing_record_paid_period(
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

  if p_subscription is not null then
    update public.member_billing b
      set stripe_subscription_id = p_subscription, updated_at = now()
      where b.member_id = paying_member
        and b.stripe_subscription_id is distinct from p_subscription;
  end if;
end;
$$;

-- What Stripe says about the subscription: active, past due or cancelled, and
-- whether it stops at the end of the period.
create function public.billing_set_status(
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
begin
  update public.member_billing b
    set status = p_status,
        stripe_subscription_id = coalesce(p_subscription, b.stripe_subscription_id),
        cancel_at_period_end = p_cancel_at_period_end,
        current_period_end = p_current_period_end,
        updated_at = now()
    where b.stripe_customer_id = p_customer;
  if not found then
    raise exception 'unknown_customer';
  end if;
end;
$$;

revoke execute on function
  public.billing_claim_event(text, text),
  public.billing_customer(uuid),
  public.billing_link(uuid, text, text),
  public.billing_record_paid_period(text, text, text, text, timestamptz, timestamptz, numeric, numeric),
  public.billing_set_status(text, text, text, boolean, timestamptz)
from public, anon, authenticated;

grant execute on function
  public.billing_claim_event(text, text),
  public.billing_customer(uuid),
  public.billing_link(uuid, text, text),
  public.billing_record_paid_period(text, text, text, text, timestamptz, timestamptz, numeric, numeric),
  public.billing_set_status(text, text, text, boolean, timestamptz)
to service_role;

-- ------------------------------------------------------------------- members
-- The caller's billing status, without Stripe ids. No row before they join.
create function public.my_billing()
returns table (status text, cancel_at_period_end boolean, current_period_end timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select b.status, b.cancel_at_period_end, b.current_period_end
  from public.member_billing b
  where b.member_id = (select auth.uid());
$$;

revoke execute on function public.my_billing() from public, anon;
grant execute on function public.my_billing() to authenticated;

-- The Stripe ids are erased with the account. Paid periods stay (ADR-010).
create function private.erase_billing()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.member_billing where member_id = old.id;
  return null;
end;
$$;
revoke execute on function private.erase_billing() from public, anon, authenticated;
create trigger on_auth_user_deleted_billing
  after delete on auth.users
  for each row
  execute function private.erase_billing();

-- ------------------------------------------------------- member's data copy
-- As before, with the member's billing status added (no Stripe ids).
create or replace function public.my_data()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  profile jsonb;
begin
  -- An erased account may still hold a sign-in for a while. It gets nothing.
  select jsonb_build_object(
           'full_name', m.full_name,
           'email', m.email,
           'phone', m.phone,
           'emirate_of_residence', m.emirate_of_residence,
           'consent_version', m.consent_version,
           'consented_at', m.consented_at,
           'created_at', m.created_at,
           'deletion_requested_at', m.deletion_requested_at)
    into profile
    from public.members m
    where m.id = caller and m.deleted_at is null;
  if profile is null then
    raise exception 'no_account';
  end if;

  -- That a copy was given, never what was in it.
  insert into public.audit_log (actor_id, action, entity, entity_id)
  values (caller, 'data_copy', 'members', caller);

  return jsonb_build_object(
    'generated_at', now(),
    'profile', profile,
    'memberships', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'plan', p.name,
               'status', s.status,
               'period_start', s.period_start,
               'period_end', s.period_end,
               'price_aed', s.amount_aed) order by s.period_start desc), '[]'::jsonb)
      from public.subscriptions s
      left join public.plans p on p.id = s.plan_id
      where s.member_id = caller),
    'billing', (
      select jsonb_build_object(
               'status', b.status,
               'cancel_at_period_end', b.cancel_at_period_end,
               'current_period_end', b.current_period_end)
      from public.member_billing b
      where b.member_id = caller),
    'visits', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'gym', g.name,
               'emirate', g.emirate,
               'checked_in_at', c.checked_in_at,
               'method', c.verification_method) order by c.checked_in_at desc), '[]'::jsonb)
      from public.check_ins c
      join public.gym_locations g on g.id = c.gym_location_id
      where c.member_id = caller),
    'workouts', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'title', w.title,
               'completed_at', l.completed_at,
               'duration_min', l.duration_min) order by l.completed_at desc), '[]'::jsonb)
      from public.workout_logs l
      join public.workouts w on w.id = l.workout_id
      where l.member_id = caller),
    'programs', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'title', p.title,
               'started_at', e.started_at,
               'ended_at', e.ended_at) order by e.started_at desc), '[]'::jsonb)
      from public.program_enrolments e
      join public.programs p on p.id = e.program_id
      where e.member_id = caller));
end;
$$;
