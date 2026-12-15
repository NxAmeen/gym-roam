-- Stop renewal when an account is erased (ADR-010, ADR-004).
-- Erasing a member deletes their Stripe ids. If renewal was still on, Stripe
-- would keep charging a person we can no longer find, and the webhook would
-- ignore the payments. So the subscription id is first saved on a private stop
-- list. A server function then cancels it at Stripe, once an hour. The list
-- holds no member id and no personal data, only the Stripe reference.

create extension if not exists pg_net;

create table public.billing_stops (
  id uuid primary key default gen_random_uuid(),
  stripe_subscription_id text not null unique,
  queued_at timestamptz not null default now(),
  stopped_at timestamptz,
  attempts integer not null default 0,
  last_error text
);

comment on table public.billing_stops is 'Stripe subscriptions to cancel because the member was erased. No member id.';
comment on column public.billing_stops.last_error is 'A short reason code from the last failed try. Never personal data.';

create index billing_stops_waiting_idx on public.billing_stops (queued_at) where stopped_at is null;

alter table public.billing_stops enable row level security;
revoke all on public.billing_stops from anon, authenticated;

create trigger billing_stops_audit
  after insert or update or delete on public.billing_stops
  for each row execute function private.write_audit_row();

-- ------------------------------------------------------------------ erasing
-- As before, but a renewal that is still on is queued before the ids go.
-- Skipped: no subscription yet, already cancelled, or already set to end.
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
  on conflict (stripe_subscription_id) do nothing;

  delete from public.member_billing where member_id = old.id;
  return null;
end;
$$;

-- ---------------------------------------------------------------- the server
-- What is waiting to be cancelled, oldest first.
create function public.billing_next_stops(p_limit integer default 20)
returns table (id uuid, stripe_subscription_id text)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.stripe_subscription_id
    from public.billing_stops s
    where s.stopped_at is null
    order by s.queued_at, s.id
    limit greatest(least(coalesce(p_limit, 20), 100), 1);
$$;

-- Records one try. No error means Stripe has stopped it. A finished entry
-- is never changed again.
create function public.billing_mark_stop(p_id uuid, p_error text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.billing_stops
    set attempts = attempts + 1,
        stopped_at = case when p_error is null then now() else null end,
        last_error = case when p_error is null then null else left(p_error, 200) end
    where id = p_id and stopped_at is null;
end;
$$;

revoke execute on function
  public.billing_next_stops(integer),
  public.billing_mark_stop(uuid, text)
from public, anon, authenticated;

grant execute on function
  public.billing_next_stops(integer),
  public.billing_mark_stop(uuid, text)
to service_role;

-- --------------------------------------------------------------- the hourly call
-- Asks the stop function to run, only when something is waiting. Its address
-- and password live in the database vault, set by hand for each environment
-- (docs/runbooks/payouts.md). With no entries there, it does nothing.
create function private.call_stop_function()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  fn_url text;
  fn_secret text;
begin
  if not exists (select 1 from public.billing_stops where stopped_at is null) then
    return;
  end if;

  select decrypted_secret into fn_url
    from vault.decrypted_secrets where name = 'billing_stop_url';
  select decrypted_secret into fn_secret
    from vault.decrypted_secrets where name = 'billing_stop_secret';
  if fn_url is null or fn_secret is null then
    return;
  end if;

  perform net.http_post(
    url := fn_url,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-billing-stop-secret', fn_secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 20000);
end;
$$;
revoke execute on function private.call_stop_function() from public, anon, authenticated;

select cron.schedule('stop-erased-billing', '5 * * * *', 'select private.call_stop_function()');
