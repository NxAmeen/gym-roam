-- Corrections to an approved month (ADR-006, rule 6). The approved month never
-- changes. A correction waits, and joins the next month that is calculated. It
-- can add or deduct. A deduction stops when the gym is owed nothing, and the
-- rest waits for a later month. Nothing here moves money.

create table public.settlement_corrections (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references public.partners (id) on delete restrict,
  -- The first day of the approved month that was wrong.
  corrects_month date not null check (extract(day from corrects_month) = 1),
  -- Above zero adds to what the gym is owed, below zero deducts.
  amount numeric(10, 2) not null check (amount <> 0),
  -- The gym's owner reads this. It must not name a member.
  reason text not null check (length(reason) between 1 and 200),
  created_by uuid,
  created_at timestamptz not null default now(),
  withdrawn_by uuid,
  withdrawn_at timestamptz,
  withdraw_reason text,
  check ((withdrawn_at is null) = (withdraw_reason is null))
);
create index settlement_corrections_partner_idx
  on public.settlement_corrections (partner_id, corrects_month);

-- How much of a correction one month used. A deduction may need several months.
create table public.settlement_correction_lines (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.settlement_runs (id) on delete restrict,
  correction_id uuid not null references public.settlement_corrections (id) on delete restrict,
  partner_id uuid not null references public.partners (id) on delete restrict,
  amount numeric(10, 2) not null check (amount <> 0),
  unique (run_id, correction_id)
);
create index settlement_correction_lines_correction_idx
  on public.settlement_correction_lines (correction_id);

-- net_amount is gross_amount - fees + corrections_amount, and never below zero.
alter table public.settlements
  add column corrections_amount numeric(12, 2) not null default 0;
-- True when corrections changed after a draft was calculated.
alter table public.settlement_runs
  add column needs_recalculation boolean not null default false;

-- Administrators only, through the functions below.
alter table public.settlement_corrections enable row level security;
alter table public.settlement_correction_lines enable row level security;
revoke all on public.settlement_corrections, public.settlement_correction_lines
  from anon, authenticated;

create trigger settlement_corrections_audit
  after insert or update or delete on public.settlement_corrections
  for each row execute function private.write_audit_row();
create trigger settlement_correction_lines_audit
  after insert or update or delete on public.settlement_correction_lines
  for each row execute function private.write_audit_row();

-- Lines lock with their month, like every other settlement record.
create trigger settlement_correction_lines_locked
  before update or delete on public.settlement_correction_lines
  for each row execute function private.refuse_approved_settlement_change();

-- The only change allowed is withdrawing, once. This holds even for the
-- database owner.
create function private.refuse_correction_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and old.withdrawn_at is null and new.withdrawn_at is not null
     and (new.id, new.partner_id, new.corrects_month, new.amount, new.reason,
          new.created_by, new.created_at)
       is not distinct from
         (old.id, old.partner_id, old.corrects_month, old.amount, old.reason,
          old.created_by, old.created_at)
  then
    return new;
  end if;
  raise exception 'correction_locked';
end;
$$;
revoke execute on function private.refuse_correction_change() from public, anon, authenticated;

create trigger settlement_corrections_locked
  before update or delete on public.settlement_corrections
  for each row execute function private.refuse_correction_change();

-- -------------------------------------------------------- add and withdraw
-- Any day of the month means that month.
create function public.admin_add_correction(
  p_partner uuid, p_month date, p_amount numeric, p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  month_first date := date_trunc('month', p_month)::date;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_paid numeric;
  v_id uuid;
begin
  perform private.require_admin();
  -- One at a time: calculating, approving and changing corrections.
  perform pg_advisory_xact_lock(hashtext('settlement_corrections'));

  if not exists (select 1 from public.partners p where p.id = p_partner) then
    raise exception 'not_found';
  end if;
  if month_first is null or not exists (
    select 1 from public.settlement_runs r where r.month = month_first and r.status = 'approved'
  ) then
    raise exception 'month_not_approved';
  end if;
  if p_amount is null or p_amount = 0 or p_amount <> round(p_amount, 2)
     or abs(p_amount) >= 100000000 then
    raise exception 'invalid_amount';
  end if;
  if length(v_reason) not between 1 and 200 then
    raise exception 'invalid_reason';
  end if;
  -- Account numbers are never stored. A UAE IBAN is AE and 21 digits.
  if regexp_replace(v_reason, '[^A-Za-z0-9]', '', 'g') ~* 'AE[0-9]{21}' then
    raise exception 'looks_like_iban';
  end if;

  -- Deductions can take back what the month paid, with its other corrections,
  -- and no more.
  select coalesce((
           select s.net_amount from public.settlements s
           join public.settlement_runs r on r.id = s.run_id
           where s.partner_id = p_partner and r.month = month_first), 0)
       + coalesce((
           select sum(c.amount) from public.settlement_corrections c
           where c.partner_id = p_partner and c.corrects_month = month_first
             and c.withdrawn_at is null), 0)
    into v_paid;
  if p_amount < 0 and v_paid + p_amount < 0 then
    raise exception 'too_much';
  end if;

  insert into public.settlement_corrections (partner_id, corrects_month, amount, reason, created_by)
  values (p_partner, month_first, p_amount, v_reason, auth.uid())
  returning id into v_id;

  update public.settlement_runs r set needs_recalculation = true
    where r.status = 'draft' and r.month > month_first and not r.needs_recalculation;
  return v_id;
end;
$$;

create function public.admin_withdraw_correction(p_correction uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reason text := btrim(coalesce(p_reason, ''));
  found_one record;
begin
  perform private.require_admin();
  -- One at a time: calculating, approving and changing corrections.
  perform pg_advisory_xact_lock(hashtext('settlement_corrections'));

  if v_reason = '' then
    raise exception 'reason_required';
  end if;
  select c.corrects_month, c.withdrawn_at into found_one
    from public.settlement_corrections c where c.id = p_correction for update;
  if not found then
    raise exception 'not_found';
  end if;
  if found_one.withdrawn_at is not null then
    raise exception 'already_withdrawn';
  end if;
  if exists (
    select 1 from public.settlement_correction_lines l
    join public.settlement_runs r on r.id = l.run_id
    where l.correction_id = p_correction and r.status = 'approved'
  ) then
    raise exception 'already_used';
  end if;

  update public.settlement_corrections c
    set withdrawn_by = auth.uid(), withdrawn_at = now(), withdraw_reason = v_reason
    where c.id = p_correction;
  -- A draft that used it is wrong until it is calculated again.
  update public.settlement_runs r set needs_recalculation = true
    where r.status = 'draft' and r.month > found_one.corrects_month and not r.needs_recalculation;
end;
$$;

-- Newest first. Only approved months count as used.
create function public.admin_list_corrections()
returns table (
  id uuid,
  partner_id uuid,
  legal_name text,
  corrects_month date,
  amount numeric,
  reason text,
  created_at timestamptz,
  used numeric,
  waiting numeric,
  withdrawn_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select c.id, c.partner_id, p.legal_name, c.corrects_month, c.amount::numeric, c.reason,
           c.created_at, u.used,
           case when c.withdrawn_at is null then c.amount - u.used else 0 end,
           c.withdrawn_at
    from public.settlement_corrections c
    join public.partners p on p.id = c.partner_id
    cross join lateral (
      select coalesce(sum(l.amount), 0)::numeric as used
      from public.settlement_correction_lines l
      join public.settlement_runs r on r.id = l.run_id
      where l.correction_id = c.id and r.status = 'approved'
    ) u
    order by c.created_at desc, c.id;
end;
$$;

-- --------------------------------------------------- calculate and approve
-- The same as before, except that waiting corrections are applied at the end.
create or replace function public.admin_calculate_settlement(p_month date)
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
  v_corr record;
  v_left numeric;
  v_owed numeric;
begin
  perform private.require_admin();
  -- One at a time: calculating, approving and changing corrections.
  perform pg_advisory_xact_lock(hashtext('settlement_corrections'));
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
    delete from public.settlement_correction_lines l where l.run_id = v_run;
    -- Its lines go with it.
    delete from public.settlement_memberships m where m.run_id = v_run;
    update public.settlement_runs r
      set gym_share_percent = share, calculated_by = auth.uid(), calculated_at = now(),
          needs_recalculation = false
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

  -- Corrections to earlier months, additions first, then oldest first.
  for v_corr in
    select k.id, k.partner_id, k.amount
    from public.settlement_corrections k
    where k.withdrawn_at is null and k.corrects_month < month_first
    order by (k.amount < 0), k.created_at, k.id
  loop
    select v_corr.amount - coalesce(sum(l.amount), 0) into v_left
      from public.settlement_correction_lines l where l.correction_id = v_corr.id;
    if v_left > 0 then
      -- A gym with no paid visits this month still gets its correction.
      insert into public.settlements (run_id, partner_id, period_start, period_end, gross_amount, fees, net_amount)
      values (v_run, v_corr.partner_id, month_first,
              (month_first + interval '1 month' - interval '1 day')::date, 0, 0, 0)
      on conflict (run_id, partner_id) do nothing;
    elsif v_left < 0 then
      -- Never below zero. The rest waits for a later month.
      select s.net_amount into v_owed
        from public.settlements s where s.run_id = v_run and s.partner_id = v_corr.partner_id;
      v_left := greatest(v_left, -coalesce(v_owed, 0));
    end if;
    continue when v_left = 0;

    insert into public.settlement_correction_lines (run_id, correction_id, partner_id, amount)
    values (v_run, v_corr.id, v_corr.partner_id, v_left);
    update public.settlements s
      set corrections_amount = s.corrections_amount + v_left, net_amount = s.net_amount + v_left
      where s.run_id = v_run and s.partner_id = v_corr.partner_id;
  end loop;

  return v_run;
end;
$$;

-- A draft must be up to date before it is approved.
create or replace function public.admin_approve_settlement(p_run uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_status text;
  v_stale boolean;
begin
  perform private.require_admin();
  -- One at a time: calculating, approving and changing corrections.
  perform pg_advisory_xact_lock(hashtext('settlement_corrections'));
  select r.status, r.needs_recalculation into v_status, v_stale from public.settlement_runs r where r.id = p_run for update;
  if not found then
    raise exception 'not_found';
  end if;
  if v_status = 'approved' then
    raise exception 'already_approved';
  end if;
  if v_stale then
    raise exception 'calculate_again';
  end if;
  -- Partner totals first: once the run is approved, nothing in it may change.
  update public.settlements s set status = 'approved' where s.run_id = p_run;
  update public.settlement_runs r
    set status = 'approved', approved_by = auth.uid(), approved_at = now()
    where r.id = p_run;
end;
$$;

-- ------------------------------------------------ lists that show corrections
-- The same as before, with new columns at the end. gyms_total is still the visits
-- only. platform_kept now takes corrections into account.
drop function public.admin_settlement_run(date);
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
  platform_kept numeric,
  corrections_total numeric,
  needs_recalculation boolean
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
           t.collected, t.gyms_total, t.collected - t.gyms_total - t.corrections_total,
           t.corrections_total, r.needs_recalculation
    from public.settlement_runs r
    cross join lateral (
      select count(*)::int as memberships,
             (count(*) filter (where m.amount_aed = 0))::int as without_price,
             (count(*) filter (where m.paid_visits = 0))::int as without_visits,
             coalesce(sum(m.amount_aed), 0)::numeric as collected,
             (select coalesce(sum(l.amount), 0) from public.settlement_lines l
                where l.run_id = r.id)::numeric as gyms_total,
             (select coalesce(sum(k.amount), 0) from public.settlement_correction_lines k
                where k.run_id = r.id)::numeric as corrections_total
      from public.settlement_memberships m
      where m.run_id = r.id
    ) t
    where r.month = date_trunc('month', p_month)::date;
end;
$$;

drop function public.admin_settlement_partners(uuid);
create function public.admin_settlement_partners(p_run uuid)
returns table (
  partner_id uuid,
  legal_name text,
  paid_visits integer,
  gross_amount numeric,
  fees numeric,
  net_amount numeric,
  settlement_id uuid,
  payout_id uuid,
  paid_on date,
  payout_reference text,
  corrections_amount numeric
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
           s.net_amount::numeric,
           s.id,
           o.id,
           o.paid_on,
           o.reference,
           s.corrections_amount::numeric
    from public.settlements s
    join public.partners p on p.id = s.partner_id
    left join public.payouts o on o.settlement_id = s.id and o.status = 'paid'
    where s.run_id = p_run
    order by p.legal_name;
end;
$$;

-- ------------------------------------------------------------------ owners
-- Corrections used in approved months, for the caller's own businesses. What is
-- still waiting, and anything withdrawn, is never returned. The payout is here
-- too, because a month can have corrections and no visits.
create function public.owner_corrections()
returns table (
  month date,
  gym_share_percent numeric,
  partner_name text,
  corrects_month date,
  amount numeric,
  reason text,
  paid_on date,
  payout_reference text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_owner();
  return query
    select r.month, r.gym_share_percent::numeric, p.legal_name, c.corrects_month,
           l.amount::numeric, c.reason, o.paid_on, o.reference
    from public.settlement_correction_lines l
    join public.settlement_runs r on r.id = l.run_id
    join public.settlement_corrections c on c.id = l.correction_id
    join public.partners p on p.id = l.partner_id
    join public.settlements s on s.run_id = l.run_id and s.partner_id = l.partner_id
    left join public.payouts o on o.settlement_id = s.id and o.status = 'paid'
    where r.status = 'approved'
      and l.partner_id in (select w.partner_id from public.partner_owners w
                             where w.user_id = auth.uid())
    order by r.month desc, p.legal_name, c.corrects_month, c.created_at, c.id;
end;
$$;

revoke execute on function
  public.admin_add_correction(uuid, date, numeric, text),
  public.admin_withdraw_correction(uuid, text),
  public.admin_list_corrections(),
  public.admin_settlement_run(date),
  public.admin_settlement_partners(uuid),
  public.owner_corrections()
from public, anon;

grant execute on function
  public.admin_add_correction(uuid, date, numeric, text),
  public.admin_withdraw_correction(uuid, text),
  public.admin_list_corrections(),
  public.admin_settlement_run(date),
  public.admin_settlement_partners(uuid),
  public.owner_corrections()
to authenticated;
