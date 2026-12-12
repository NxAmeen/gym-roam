-- A record that an approved month was paid to a gym business. The transfer itself
-- is made at the bank, outside this platform. Nothing here moves money.
-- A payout is always the full amount of one settlement. Mistakes are cancelled
-- with a reason and recorded again, so the history stays.

create table public.payouts (
  id uuid primary key default gen_random_uuid(),
  settlement_id uuid not null references public.settlements (id) on delete restrict,
  -- Copied from the settlement, never typed.
  amount numeric(12, 2) not null check (amount > 0),
  -- The bank's reference for the transfer. Never an account number.
  reference text not null check (length(reference) between 1 and 100),
  -- The UAE day of the transfer.
  paid_on date not null,
  status text not null default 'paid' check (status in ('paid', 'cancelled')),
  recorded_by uuid,
  recorded_at timestamptz not null default now(),
  cancelled_by uuid,
  cancelled_at timestamptz,
  cancel_reason text,
  check ((status = 'cancelled') = (cancelled_at is not null and cancel_reason is not null))
);
-- The database itself refuses to pay one settlement twice.
create unique index payouts_one_live_idx on public.payouts (settlement_id) where status = 'paid';
create index payouts_settlement_idx on public.payouts (settlement_id);

-- Administrators only, through the functions below.
alter table public.payouts enable row level security;
revoke all on public.payouts from anon, authenticated;

create trigger payouts_audit
  after insert or update or delete on public.payouts
  for each row execute function private.write_audit_row();

-- The only change allowed is cancelling. This holds even for the database owner.
create function private.refuse_payout_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and old.status = 'paid' and new.status = 'cancelled'
     and (new.id, new.settlement_id, new.amount, new.reference, new.paid_on,
          new.recorded_by, new.recorded_at)
       is not distinct from
         (old.id, old.settlement_id, old.amount, old.reference, old.paid_on,
          old.recorded_by, old.recorded_at)
  then
    return new;
  end if;
  raise exception 'payout_locked';
end;
$$;
revoke execute on function private.refuse_payout_change() from public, anon, authenticated;

create trigger payouts_locked
  before update or delete on public.payouts
  for each row execute function private.refuse_payout_change();

-- ------------------------------------------------------- record and cancel
create function public.admin_record_payout(p_settlement uuid, p_paid_on date, p_reference text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reference text := btrim(coalesce(p_reference, ''));
  owed record;
  v_payout uuid;
begin
  perform private.require_admin();

  select s.net_amount, r.status, r.approved_at into owed
    from public.settlements s
    join public.settlement_runs r on r.id = s.run_id
    where s.id = p_settlement;
  if not found then
    raise exception 'not_found';
  end if;
  if owed.status <> 'approved' then
    raise exception 'not_approved';
  end if;
  if owed.net_amount <= 0 then
    raise exception 'nothing_to_pay';
  end if;

  -- UAE days. A transfer cannot be in the future or before the approval.
  if p_paid_on is null
     or p_paid_on > (now() at time zone 'Asia/Dubai')::date
     or p_paid_on < (owed.approved_at at time zone 'Asia/Dubai')::date then
    raise exception 'invalid_date';
  end if;

  if length(v_reference) not between 1 and 100 then
    raise exception 'invalid_reference';
  end if;
  -- Account numbers are never stored. A UAE IBAN is AE and 21 digits.
  if regexp_replace(v_reference, '[^A-Za-z0-9]', '', 'g') ~* 'AE[0-9]{21}' then
    raise exception 'looks_like_iban';
  end if;

  begin
    insert into public.payouts (settlement_id, amount, reference, paid_on, recorded_by)
    values (p_settlement, owed.net_amount, v_reference, p_paid_on, auth.uid())
    returning id into v_payout;
  exception when unique_violation then
    raise exception 'already_paid';
  end;
  return v_payout;
end;
$$;

create function public.admin_cancel_payout(p_payout uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reason text := btrim(coalesce(p_reason, ''));
  v_status text;
begin
  perform private.require_admin();
  if v_reason = '' then
    raise exception 'reason_required';
  end if;
  select p.status into v_status from public.payouts p where p.id = p_payout for update;
  if not found then
    raise exception 'not_found';
  end if;
  if v_status = 'cancelled' then
    raise exception 'already_cancelled';
  end if;
  update public.payouts p
    set status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now(), cancel_reason = v_reason
    where p.id = p_payout;
end;
$$;

-- -------------------------------------------------- lists that show payouts
-- The same as before, with new columns at the end. Adding a column to a result
-- needs the function to be dropped first.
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
  payout_reference text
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
           o.reference
    from public.settlements s
    join public.partners p on p.id = s.partner_id
    left join public.payouts o on o.settlement_id = s.id and o.status = 'paid'
    where s.run_id = p_run
    order by p.legal_name;
end;
$$;

-- Owners see when a month was paid and the reference. A cancelled payout, its
-- reason and who recorded it are never returned.
drop function public.owner_statements();
create function public.owner_statements()
returns table (
  month date,
  gym_share_percent numeric,
  approved_at timestamptz,
  partner_name text,
  gym_location_id uuid,
  branch_name text,
  paid_visits integer,
  amount numeric,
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
    select r.month,
           r.gym_share_percent::numeric,
           r.approved_at,
           p.legal_name,
           g.id,
           g.name,
           sum(l.paid_visits)::integer,
           sum(l.amount)::numeric,
           o.paid_on,
           o.reference
    from public.settlement_lines l
    join public.settlement_runs r on r.id = l.run_id
    join public.gym_locations g on g.id = l.gym_location_id
    join public.partners p on p.id = l.partner_id
    join public.settlements s on s.run_id = l.run_id and s.partner_id = l.partner_id
    left join public.payouts o on o.settlement_id = s.id and o.status = 'paid'
    where r.status = 'approved'
      -- A suspended business keeps its history: ownership, not status, decides.
      and l.partner_id in (select w.partner_id from public.partner_owners w
                             where w.user_id = auth.uid())
    group by r.month, r.gym_share_percent, r.approved_at, p.legal_name, g.id, g.name,
             o.paid_on, o.reference
    order by r.month desc, p.legal_name, g.name;
end;
$$;

revoke execute on function
  public.admin_record_payout(uuid, date, text),
  public.admin_cancel_payout(uuid, text),
  public.admin_settlement_partners(uuid),
  public.owner_statements()
from public, anon;

grant execute on function
  public.admin_record_payout(uuid, date, text),
  public.admin_cancel_payout(uuid, text),
  public.admin_settlement_partners(uuid),
  public.owner_statements()
to authenticated;
