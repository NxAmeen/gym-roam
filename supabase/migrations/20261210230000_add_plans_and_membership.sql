-- Plans a member can be on, and the server's answer to "am I a member right now?".
-- Payments are not built yet, so nothing here charges anyone.

create table public.plans (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  price numeric(10, 2) not null check (price >= 0),
  currency text not null default 'AED' check (currency = 'AED'),
  billing_interval text not null default 'month' check (billing_interval = 'month'),
  -- null means unlimited visits. No limit is enforced yet.
  visit_limit integer check (visit_limit > 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

comment on table public.plans is 'Plans a member can be on. Only administrators change them.';

alter table public.plans enable row level security;
revoke all on public.plans from anon, authenticated;
grant select (id, name, price, currency, billing_interval, visit_limit, is_active)
  on public.plans to authenticated;
create policy plans_select_on_sale on public.plans
  for select to authenticated
  using (is_active);

-- Price changes are sensitive, so they are logged.
create trigger plans_audit
  after insert or update or delete on public.plans
  for each row execute function private.write_audit_row();

alter table public.subscriptions
  add column plan_id uuid references public.plans (id) on delete restrict;
grant select (plan_id) on public.subscriptions to authenticated;

-- The same rule as check-in uses: active status and inside the period.
-- Returns one row. Plan fields are null when there is no membership or no plan.
create function public.my_membership()
returns table (
  is_member boolean,
  valid_until timestamptz,
  plan_name text,
  price numeric(10, 2),
  currency text,
  billing_interval text
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    s.id is not null,
    s.period_end,
    p.name,
    p.price,
    p.currency,
    p.billing_interval
  from (select 1) as one
  left join lateral (
    select id, plan_id, period_end
    from public.subscriptions
    where member_id = (select auth.uid())
      and status = 'active'
      and now() >= period_start
      and now() < period_end
    order by period_end desc
    limit 1
  ) s on true
  left join public.plans p on p.id = s.plan_id;
$$;

revoke execute on function public.my_membership() from public, anon;
grant execute on function public.my_membership() to authenticated;
