-- Monthly partner settlements, as decided in ADR-006 (docs/adr/006-payout-model.md).
-- Each member period's gym share is split between the gyms that member visited,
-- by paid visits: at most one per member, per branch, per UAE day.
-- Only administrators calculate, view and approve. An approved run never changes.
-- Nothing here moves money.

-- ------------------------------------------------------- price of each period
-- A copy of what the period cost, so a later plan price change does not change
-- old settlements. Payments will fill in the real amount once they exist.
alter table public.subscriptions
  add column amount_aed numeric(10, 2) check (amount_aed >= 0);

create function private.copy_plan_price()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.amount_aed is null and new.plan_id is not null then
    select p.price into new.amount_aed from public.plans p where p.id = new.plan_id;
  end if;
  return new;
end;
$$;
revoke execute on function private.copy_plan_price() from public, anon, authenticated;

create trigger subscriptions_copy_price
  before insert on public.subscriptions
  for each row execute function private.copy_plan_price();

-- Periods created before this change. Only local test data exists so far.
update public.subscriptions s
  set amount_aed = p.price
  from public.plans p
  where p.id = s.plan_id and s.amount_aed is null;

-- -------------------------------------------------------------- gyms' share
create table public.payout_settings (
  id uuid primary key default gen_random_uuid(),
  -- Only one row may exist.
  singleton boolean not null default true unique check (singleton),
  -- The percentage of each period's amount that goes to gyms. Null until the
  -- owner decides it, and nothing can be calculated until then.
  gym_share_percent numeric(5, 2) check (gym_share_percent > 0 and gym_share_percent <= 100),
  updated_at timestamptz not null default now()
);
insert into public.payout_settings default values;

-- ---------------------------------------------------------------- the runs
-- One run per month: the periods that ended in that month, UAE time.
create table public.settlement_runs (
  id uuid primary key default gen_random_uuid(),
  -- The first day of the month.
  month date not null unique check (extract(day from month) = 1),
  -- Copied when calculated, so a later change to the setting does not apply.
  gym_share_percent numeric(5, 2) not null,
  status text not null default 'draft' check (status in ('draft', 'approved')),
  calculated_by uuid,
  calculated_at timestamptz not null default now(),
  approved_by uuid,
  approved_at timestamptz
);

-- Every period counted in a run, including those with no visits.
create table public.settlement_memberships (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.settlement_runs (id) on delete restrict,
  -- unique: a period is settled once, in the month it ended.
  subscription_id uuid not null unique references public.subscriptions (id) on delete restrict,
  amount_aed numeric(10, 2) not null,
  gym_share numeric(10, 2) not null,
  paid_visits integer not null
);
create index settlement_memberships_run_idx on public.settlement_memberships (run_id);

-- What one period pays one branch. No member details.
create table public.settlement_lines (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.settlement_runs (id) on delete restrict,
  membership_id uuid not null references public.settlement_memberships (id) on delete cascade,
  partner_id uuid not null references public.partners (id) on delete restrict,
  gym_location_id uuid not null references public.gym_locations (id) on delete restrict,
  paid_visits integer not null check (paid_visits > 0),
  amount numeric(10, 2) not null check (amount >= 0),
  unique (membership_id, gym_location_id)
);
create index settlement_lines_run_idx on public.settlement_lines (run_id, partner_id);

-- What the platform owes each gym business for the month.
create table public.settlements (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.settlement_runs (id) on delete restrict,
  partner_id uuid not null references public.partners (id) on delete restrict,
  period_start date not null,
  period_end date not null,
  gross_amount numeric(12, 2) not null,
  fees numeric(12, 2) not null default 0,
  net_amount numeric(12, 2) not null,
  status text not null default 'draft' check (status in ('draft', 'approved')),
  unique (run_id, partner_id)
);

-- Administrators only, through the functions below.
alter table public.payout_settings enable row level security;
alter table public.settlement_runs enable row level security;
alter table public.settlement_memberships enable row level security;
alter table public.settlement_lines enable row level security;
alter table public.settlements enable row level security;
revoke all on public.payout_settings, public.settlement_runs, public.settlement_memberships,
  public.settlement_lines, public.settlements from anon, authenticated;

create trigger payout_settings_audit
  after insert or update or delete on public.payout_settings
  for each row execute function private.write_audit_row();
create trigger settlement_runs_audit
  after insert or update or delete on public.settlement_runs
  for each row execute function private.write_audit_row();
create trigger settlements_audit
  after insert or update or delete on public.settlements
  for each row execute function private.write_audit_row();

-- Settled records are never edited (CLAUDE.md, Payouts). This holds even for
-- the database owner. Corrections will be new lines in a later month.
create function private.refuse_approved_settlement_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'settlement_runs' then
    if old.status = 'approved' then
      raise exception 'already_approved';
    end if;
  elsif exists (
    select 1 from public.settlement_runs r where r.id = old.run_id and r.status = 'approved'
  ) then
    raise exception 'already_approved';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;
revoke execute on function private.refuse_approved_settlement_change() from public, anon, authenticated;

create trigger settlement_runs_locked
  before update or delete on public.settlement_runs
  for each row execute function private.refuse_approved_settlement_change();
create trigger settlement_memberships_locked
  before update or delete on public.settlement_memberships
  for each row execute function private.refuse_approved_settlement_change();
create trigger settlement_lines_locked
  before update or delete on public.settlement_lines
  for each row execute function private.refuse_approved_settlement_change();
create trigger settlements_locked
  before update or delete on public.settlements
  for each row execute function private.refuse_approved_settlement_change();

-- --------------------------------------------------------------- functions
create function public.admin_gym_share()
returns numeric
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return (select s.gym_share_percent from public.payout_settings s);
end;
$$;

create function public.admin_set_gym_share(p_percent numeric)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  if p_percent is null or p_percent <= 0 or p_percent > 100 then
    raise exception 'invalid_share';
  end if;
  update public.payout_settings s
    set gym_share_percent = p_percent, updated_at = now()
    where s.singleton;
end;
$$;

-- Calculates the month that p_month falls in, as a draft. Calculating a draft
-- again replaces its results. Returns the run id.
create function public.admin_calculate_settlement(p_month date)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  month_first date := date_trunc('month', p_month)::date;
  -- Midnight in the UAE at the start and the end of the month.
  month_start timestamptz := month_first::timestamp at time zone 'Asia/Dubai';
  month_end timestamptz := (month_first + interval '1 month')::timestamp at time zone 'Asia/Dubai';
  share numeric(5, 2);
  v_run uuid;
  v_status text;
begin
  perform private.require_admin();
  if p_month is null then
    raise exception 'month_required';
  end if;
  if now() < month_end then
    raise exception 'month_not_over';
  end if;
  select s.gym_share_percent into share from public.payout_settings s;
  if share is null then
    raise exception 'share_not_set';
  end if;

  select r.id, r.status into v_run, v_status
    from public.settlement_runs r where r.month = month_first
    for update;
  if v_status = 'approved' then
    raise exception 'already_approved';
  end if;

  if v_run is null then
    insert into public.settlement_runs (month, gym_share_percent, calculated_by)
    values (month_first, share, auth.uid())
    returning id into v_run;
  else
    delete from public.settlements s where s.run_id = v_run;
    -- Its lines go with it.
    delete from public.settlement_memberships m where m.run_id = v_run;
    update public.settlement_runs r
      set gym_share_percent = share, calculated_by = auth.uid(), calculated_at = now()
      where r.id = v_run;
  end if;

  -- Periods that ended in the month, whatever their status: they were paid.
  -- A period already counted in another month is not counted again.
  insert into public.settlement_memberships (run_id, subscription_id, amount_aed, gym_share, paid_visits)
  select v_run,
         s.id,
         coalesce(s.amount_aed, 0),
         -- Rounded down to the fils. The platform keeps the rest.
         floor(coalesce(s.amount_aed, 0) * share) / 100,
         (select count(*)::int from (
            select distinct c.gym_location_id, (c.checked_in_at at time zone 'Asia/Dubai')::date
            from public.check_ins c
            where c.member_id = s.member_id
              and c.checked_in_at >= s.period_start
              and c.checked_in_at < s.period_end) as paid)
  from public.subscriptions s
  where s.period_end > month_start
    and s.period_end <= month_end
    and not exists (
      select 1 from public.settlement_memberships m where m.subscription_id = s.id);

  -- Each period's share split by paid visits, rounded down to the fils. The
  -- leftover fils go to the branch with the most visits, then the earliest.
  with visits as (
    select m.id as membership_id,
           m.gym_share,
           m.paid_visits as total_visits,
           c.gym_location_id,
           count(distinct (c.checked_in_at at time zone 'Asia/Dubai')::date)::int as visits,
           min(c.checked_in_at) as first_visit
    from public.settlement_memberships m
    join public.subscriptions s on s.id = m.subscription_id
    join public.check_ins c
      on c.member_id = s.member_id
     and c.checked_in_at >= s.period_start
     and c.checked_in_at < s.period_end
    where m.run_id = v_run and m.gym_share > 0
    group by m.id, m.gym_share, m.paid_visits, c.gym_location_id
  ),
  shares as (
    select v.*,
           floor(v.gym_share * 100 * v.visits / v.total_visits) / 100 as base,
           row_number() over (partition by v.membership_id
                              order by v.visits desc, v.first_visit, v.gym_location_id) as place
    from visits v
  )
  insert into public.settlement_lines (run_id, membership_id, partner_id, gym_location_id, paid_visits, amount)
  select v_run,
         sh.membership_id,
         g.partner_id,
         sh.gym_location_id,
         sh.visits,
         sh.base + case
           when sh.place = 1 then sh.gym_share - sum(sh.base) over (partition by sh.membership_id)
           else 0
         end
  from shares sh
  join public.gym_locations g on g.id = sh.gym_location_id;

  -- No fees yet.
  insert into public.settlements (run_id, partner_id, period_start, period_end, gross_amount, fees, net_amount)
  select v_run,
         l.partner_id,
         month_first,
         (month_first + interval '1 month' - interval '1 day')::date,
         sum(l.amount),
         0,
         sum(l.amount)
  from public.settlement_lines l
  where l.run_id = v_run
  group by l.partner_id;

  return v_run;
end;
$$;

create function public.admin_approve_settlement(p_run uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_status text;
begin
  perform private.require_admin();
  select r.status into v_status from public.settlement_runs r where r.id = p_run for update;
  if not found then
    raise exception 'not_found';
  end if;
  if v_status = 'approved' then
    raise exception 'already_approved';
  end if;
  -- Partner totals first: once the run is approved, nothing in it may change.
  update public.settlements s set status = 'approved' where s.run_id = p_run;
  update public.settlement_runs r
    set status = 'approved', approved_by = auth.uid(), approved_at = now()
    where r.id = p_run;
end;
$$;

-- The run for the month that p_month falls in. No rows if never calculated.
create function public.admin_settlement_run(p_month date)
returns table (
  id uuid,
  month date,
  status text,
  gym_share_percent numeric,
  calculated_at timestamptz,
  approved_at timestamptz,
  memberships integer,
  memberships_without_price integer,
  memberships_without_visits integer,
  collected numeric,
  gyms_total numeric,
  platform_kept numeric
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select r.id, r.month, r.status, r.gym_share_percent::numeric, r.calculated_at, r.approved_at,
           t.memberships, t.without_price, t.without_visits,
           t.collected, t.gyms_total, t.collected - t.gyms_total
    from public.settlement_runs r
    cross join lateral (
      select count(*)::int as memberships,
             (count(*) filter (where m.amount_aed = 0))::int as without_price,
             (count(*) filter (where m.paid_visits = 0))::int as without_visits,
             coalesce(sum(m.amount_aed), 0)::numeric as collected,
             (select coalesce(sum(l.amount), 0) from public.settlement_lines l
                where l.run_id = r.id)::numeric as gyms_total
      from public.settlement_memberships m
      where m.run_id = r.id
    ) t
    where r.month = date_trunc('month', p_month)::date;
end;
$$;

-- What each gym business is owed in a run.
create function public.admin_settlement_partners(p_run uuid)
returns table (
  partner_id uuid,
  legal_name text,
  paid_visits integer,
  gross_amount numeric,
  fees numeric,
  net_amount numeric
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select s.partner_id,
           p.legal_name,
           (select coalesce(sum(l.paid_visits), 0)::int from public.settlement_lines l
              where l.run_id = s.run_id and l.partner_id = s.partner_id),
           s.gross_amount::numeric,
           s.fees::numeric,
           s.net_amount::numeric
    from public.settlements s
    join public.partners p on p.id = s.partner_id
    where s.run_id = p_run
    order by p.legal_name;
end;
$$;

revoke execute on function
  public.admin_gym_share(),
  public.admin_set_gym_share(numeric),
  public.admin_calculate_settlement(date),
  public.admin_approve_settlement(uuid),
  public.admin_settlement_run(date),
  public.admin_settlement_partners(uuid)
from public, anon;

grant execute on function
  public.admin_gym_share(),
  public.admin_set_gym_share(numeric),
  public.admin_calculate_settlement(date),
  public.admin_approve_settlement(uuid),
  public.admin_settlement_run(date),
  public.admin_settlement_partners(uuid)
to authenticated;
