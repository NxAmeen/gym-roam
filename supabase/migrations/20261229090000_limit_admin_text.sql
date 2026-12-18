-- Length limits on administrator text, held by the database.
--
-- Found by the security test: an administrator could save a 100,000-character
-- gym business name. The dashboard now stops typing at the same limits. A
-- null value is still allowed where the column allows it.
--
-- The reasons for cancelling a payout and withdrawing a correction also
-- refuse bank account numbers, like payout references and correction reasons
-- do, and give a plain error for text over 200 characters.

alter table public.partners add constraint partners_legal_name_length check (char_length(legal_name) <= 200);
alter table public.gym_locations add constraint gym_locations_name_length check (char_length(name) <= 100);
alter table public.gym_locations add constraint gym_locations_address_length check (char_length(address) <= 300);
alter table public.partner_private add constraint partner_private_contact_name_length check (char_length(contact_name) <= 100);
alter table public.partner_private add constraint partner_private_contact_email_length check (char_length(contact_email) <= 254);
alter table public.partner_private add constraint partner_private_contact_phone_length check (char_length(contact_phone) <= 30);
alter table public.partner_private add constraint partner_private_trade_licence_number_length check (char_length(trade_licence_number) <= 50);
alter table public.workouts add constraint workouts_title_length check (char_length(title) <= 100);
alter table public.workouts add constraint workouts_category_length check (char_length(category) <= 50);
alter table public.programs add constraint programs_title_length check (char_length(title) <= 100);
alter table public.workout_exercises add constraint workout_exercises_name_length check (char_length(name) <= 100);
alter table public.workout_exercises add constraint workout_exercises_reps_length check (char_length(reps) <= 50);
alter table public.payouts add constraint payouts_cancel_reason_length check (char_length(cancel_reason) <= 200);
alter table public.settlement_corrections add constraint settlement_corrections_withdraw_reason_length check (char_length(withdraw_reason) <= 200);

CREATE OR REPLACE FUNCTION public.admin_cancel_payout(p_payout uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_reason text := btrim(coalesce(p_reason, ''));
  v_status text;
begin
  perform private.require_admin();
  if v_reason = '' then
    raise exception 'reason_required';
  end if;
  -- At most 200 characters, and never a bank account number.
  if char_length(v_reason) > 200 then
    raise exception 'invalid_reason';
  end if;
  if private.looks_like_account_number(v_reason) then
    raise exception 'looks_like_iban';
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

CREATE OR REPLACE FUNCTION public.admin_withdraw_correction(p_correction uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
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
  -- At most 200 characters, and never a bank account number.
  if char_length(v_reason) > 200 then
    raise exception 'invalid_reason';
  end if;
  if private.looks_like_account_number(v_reason) then
    raise exception 'looks_like_iban';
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
