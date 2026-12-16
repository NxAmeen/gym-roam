-- Admin billing view (view only). Administrators read the stop list for erased
-- accounts (see docs/runbooks/payouts.md, section 7) and the latest Stripe
-- events. Neither holds a member id. Nothing here changes data.

-- Every waiting entry, oldest first, then entries finished in the last 30 days,
-- newest first.
create function public.admin_list_billing_stops()
returns table (
  stripe_subscription_id text, queued_at timestamptz, stopped_at timestamptz,
  attempts integer, last_error text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select s.stripe_subscription_id, s.queued_at, s.stopped_at, s.attempts, s.last_error
    from public.billing_stops s
    where s.stopped_at is null or s.stopped_at > now() - interval '30 days'
    order by
      s.stopped_at is not null,
      case when s.stopped_at is null then s.queued_at end asc,
      s.stopped_at desc
    limit 500;
end;
$$;

-- The latest 100 events received from Stripe, newest first.
create function public.admin_list_payment_events()
returns table (id text, type text, received_at timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_admin();
  return query
    select e.id, e.type, e.received_at
    from public.payment_events e
    order by e.received_at desc, e.id
    limit 100;
end;
$$;

revoke execute on function
  public.admin_list_billing_stops(),
  public.admin_list_payment_events()
from public, anon;

grant execute on function
  public.admin_list_billing_stops(),
  public.admin_list_payment_events()
to authenticated;
