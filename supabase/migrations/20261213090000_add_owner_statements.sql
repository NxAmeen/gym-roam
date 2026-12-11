-- Gym owners read their own monthly statements: for each approved month, each
-- branch's paid visits and amount, and the gyms' share used. Drafts, other
-- businesses, platform totals and member details are never returned.
-- The settlement tables stay closed. This function is the only way in.

create function public.owner_statements()
returns table (
  month date,
  gym_share_percent numeric,
  approved_at timestamptz,
  partner_name text,
  gym_location_id uuid,
  branch_name text,
  paid_visits integer,
  amount numeric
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
           sum(l.amount)::numeric
    from public.settlement_lines l
    join public.settlement_runs r on r.id = l.run_id
    join public.gym_locations g on g.id = l.gym_location_id
    join public.partners p on p.id = l.partner_id
    where r.status = 'approved'
      -- A suspended business keeps its history: ownership, not status, decides.
      and l.partner_id in (select o.partner_id from public.partner_owners o
                             where o.user_id = auth.uid())
    group by r.month, r.gym_share_percent, r.approved_at, p.legal_name, g.id, g.name
    order by r.month desc, p.legal_name, g.name;
end;
$$;

revoke execute on function public.owner_statements() from public, anon;
grant execute on function public.owner_statements() to authenticated;
