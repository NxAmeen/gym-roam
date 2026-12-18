-- Settlement hardening, from the code health review.
--
-- 1. A month can be calculated only 24 hours after it ends. The offline
--    desk accepts a visit it saw up to 24 hours before it is sent, so a
--    month calculated or approved sooner could silently miss one, and an
--    approved month cannot change. The payouts runbook already says not to
--    calculate before the 3rd; the database now enforces the floor.
-- 2. Payout references and correction reasons refuse any real IBAN, not
--    only UAE ones. A value counts as an IBAN when it has the IBAN shape and
--    passes the standard checksum, so ordinary bank references are not
--    refused by accident. Plain account numbers without letters still pass.

-- True from 24 hours after the month ends, on UAE time. A function so a test
-- can name the moment; the database clock cannot be changed in a test.
create function private.month_closed(p_month date, at_time timestamptz default now())
returns boolean
language sql
immutable
set search_path = ''
as $$
  select at_time >=
    ((date_trunc('month', p_month)::date + interval '1 month')::timestamp at time zone 'Asia/Dubai')
    + interval '24 hours';
$$;
revoke execute on function private.month_closed(date, timestamptz) from public, anon, authenticated;

-- An IBAN: two letters, two check digits and 11 to 30 letters or digits, with
-- the standard mod-97 checksum (letters count as 10 to 35).
create function private.valid_iban(candidate text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select candidate ~ '^[A-Z]{2}[0-9]{2}[A-Z0-9]{11,30}$'
     and (
       select mod(
                string_agg(
                  case when t.ch ~ '[0-9]' then t.ch else (ascii(t.ch) - 55)::text end,
                  '' order by t.ord)::numeric,
                97) = 1
       from regexp_split_to_table(substr(candidate, 5) || substr(candidate, 1, 4), '')
            with ordinality as t(ch, ord));
$$;
revoke execute on function private.valid_iban(text) from public, anon, authenticated;

-- True when the text holds an IBAN anywhere in it: typed with spaces or
-- dashes, in lower case, or inside a sentence. Also keeps the earlier rule:
-- AE and 21 digits, even with a wrong checksum.
create function private.looks_like_account_number(p_text text)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  squeezed text := upper(regexp_replace(coalesce(p_text, ''), '[^A-Za-z0-9]', '', 'g'));
begin
  if squeezed ~ 'AE[0-9]{21}' then
    return true;
  end if;
  return exists (
    select 1
    from generate_series(1, greatest(length(squeezed) - 14, 0)) as start_at,
         generate_series(15, 34) as len
    where start_at + len - 1 <= length(squeezed)
      and private.valid_iban(substr(squeezed, start_at, len)));
end;
$$;
revoke execute on function private.looks_like_account_number(text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_calculate_settlement(p_month date)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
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
  -- Not before 24 hours after the month ends: a gym desk without a
  -- connection can still send a visit it saw before midnight for that long.
  if not private.month_closed(month_first) then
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

CREATE OR REPLACE FUNCTION public.admin_record_payout(p_settlement uuid, p_paid_on date, p_reference text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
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
  -- Account numbers are never stored: no IBAN from any country.
  if private.looks_like_account_number(v_reference) then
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

CREATE OR REPLACE FUNCTION public.admin_add_correction(p_partner uuid, p_month date, p_amount numeric, p_reason text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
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
  -- Account numbers are never stored: no IBAN from any country.
  if private.looks_like_account_number(v_reason) then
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
