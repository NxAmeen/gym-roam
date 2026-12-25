-- A member asking for a new code while the desk checks the old one could make
-- either request fail with a deadlock: this function locked the member's visits
-- and then their codes, and the desk functions lock them in the other order.
-- Only the order of the steps changes. Results and rights stay the same.

CREATE OR REPLACE FUNCTION public.issue_access_token()
 RETURNS TABLE(code text, valid_until timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  -- 31 characters: no 0, O, 1, I or L.
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  caller uuid := auth.uid();
  new_code text := '';
  byte int;
begin
  if caller is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;
  if not private.has_current_consent(caller) then
    raise exception 'consent_required';
  end if;
  if not private.has_active_subscription(caller) then
    raise exception 'no_active_subscription';
  end if;

  perform pg_advisory_xact_lock(hashtext(caller::text));

  update public.access_tokens
    set expires_at = now()
    where member_id = caller and used_at is null and expires_at > now();

  -- After the update, not before: the desk locks the code first and then the
  -- member's visits. The other way round, the two could block each other.
  if private.visit_limit_reached(caller, now()) then
    raise exception 'visit_limit_reached';
  end if;

  while length(new_code) < 8 loop
    byte := get_byte(extensions.gen_random_bytes(1), 0);
    -- 248 = 31 * 8. Rejecting higher bytes keeps every character equally likely.
    if byte < 248 then
      new_code := new_code || substr(alphabet, (byte % 31) + 1, 1);
    end if;
  end loop;

  insert into public.access_tokens (member_id, token_hash, expires_at)
  values (
    caller,
    encode(sha256(convert_to(new_code, 'utf8')), 'hex'),
    now() + interval '60 seconds'
  );

  return query select new_code, now() + interval '60 seconds';
end;
$function$;
