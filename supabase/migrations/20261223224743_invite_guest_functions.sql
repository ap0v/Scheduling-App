-- Guest functions for invite links. Guests have no account, so these functions are the only way they can
-- read an event or respond to it. See docs/invitation_plan.md.
--
-- Each guest function:
--   * is security definer with an empty search_path: it runs with its owner's rights, so it checks
--     everything itself,
--   * takes token hashes (hex SHA-256), never raw tokens: the backend hashes them first,
--   * returns only what a guest may see. Anyone holding the link can call these functions directly through
--     PostgREST with the publishable key, so whatever they return is public to that person. In particular
--     they never return calendar IDs, profile IDs, other guests' details or the organizer's email.
--
-- Errors have a fixed message, for the backend to match on, and a "PTxxx" errcode, which PostgREST turns
-- into HTTP status xxx:
--
--   message              errcode  raised when
--   invalid_invite_link  PT404    the link is unknown or revoked, or the event or its calendar is deleted
--   event_cancelled      PT410    the event is cancelled
--   event_ended          PT410    the event is over
--   invalid_name         PT400    the name is blank, longer than 100 characters or has control characters
--   invalid_email        PT400    the email doesn't look like an email address
--   invalid_response     PT400    the response isn't accepted, tentative (shown as Maybe) or declined
--   invalid_edit_token   PT400    the edit token hash isn't 64 lower-case hex characters
--   already_responded    PT409    someone with this email has already responded to the event
--   invite_full          PT409    the event already has 200 responses through its link
--   not_found            PT404    no response to this event matches the edit token


-- 1. Attendees who respond through the link ----------------------------------------------------------

alter table public.event_attendees
  -- 'link' for guests who responded through the invite link, 'manual' for everyone else, including the
  -- organizer row and attendees the creator adds by hand.
  add column source varchar(10) not null default 'manual',
  -- The hex SHA-256 of the edit token kept in the guest's browser. It lets them change their response.
  add column edit_token_hash text,
  add constraint event_attendees_source_check check (source in ('manual', 'link')),
  add constraint event_attendees_edit_token_hash_format_check
    check (edit_token_hash is null or edit_token_hash ~ '^[0-9a-f]{64}$'),
  -- Guests who responded through the link have an edit token, and nobody else does.
  add constraint event_attendees_link_edit_token_check
    check ((source = 'link') = (edit_token_hash is not null));

-- An edit token belongs to exactly one response. This index also finds that response.
create unique index event_attendees_edit_token_hash_key
  on public.event_attendees using btree (edit_token_hash)
  where edit_token_hash is not null;


-- 2. Shared check ------------------------------------------------------------------------------------

-- Returns the event an active invite link points to. Raises invalid_invite_link, event_cancelled or
-- event_ended unless guests can still respond to it. Every guest function calls this first.
--
-- It is security invoker and only its owner may run it. The guest functions below run as that owner,
-- because they are security definer. Anyone else is refused.
create function public.resolve_invite_link (
  p_link_hash text
)
  returns public.events
  language plpgsql
  stable
  security invoker
  set search_path to ''
  as $function$
declare
  event_row public.events;
  local_today date;
begin
  select event_record.*
  into event_row
  from public.event_invite_links as invite_link
    join public.events as event_record on event_record.id = invite_link.event_id
    join public.calendars as calendar_record on calendar_record.id = event_record.calendar_id
    join public.profiles as owner_record on owner_record.id = calendar_record.owner_profile_id
  where invite_link.token_hash = p_link_hash
    and invite_link.revoked_at is null
    and event_record.deleted_at is null
    and calendar_record.deleted_at is null
    and owner_record.deleted_at is null;

  if not found then
    raise exception using errcode = 'PT404', message = 'invalid_invite_link';
  end if;

  if event_row.status = 'cancelled' then
    raise exception using errcode = 'PT410', message = 'event_cancelled';
  end if;

  -- A recurring event continues after its first occurrence, so only a one-off event can be over.
  if event_row.recurrence_rule is null then
    if event_row.is_all_day then
      -- ends_on is exclusive: an all-day event on 5 January has ends_on = 6 January. All-day events may
      -- have no time zone of their own, so fall back to the calendar's.
      select (now() at time zone coalesce(event_row.event_time_zone, calendar_record.time_zone))::date
      into local_today
      from public.calendars as calendar_record
      where calendar_record.id = event_row.calendar_id;

      if event_row.ends_on <= local_today then
        raise exception using errcode = 'PT410', message = 'event_ended';
      end if;
    elsif event_row.ends_at <= now() then
      raise exception using errcode = 'PT410', message = 'event_ended';
    end if;
  end if;

  return event_row;
end;
$function$;


-- 3. Guest functions ---------------------------------------------------------------------------------

-- The invite page: the event's details and, if p_edit_hash matches a guest of this event, that guest's
-- own response.
create function public.invite_get (
  p_link_hash text,
  p_edit_hash text default null
)
  returns jsonb
  language plpgsql
  stable
  security definer
  set search_path to ''
  as $function$
declare
  event_row public.events;
  organizer_name text;
  guest jsonb;
begin
  event_row := public.resolve_invite_link(p_link_hash);

  select profile_record.display_name
  into organizer_name
  from public.profiles as profile_record
  where profile_record.id = event_row.created_by_profile_id;

  -- An edit token that matches nothing, for example because the organizer deleted the response, is
  -- ignored rather than an error: the guest just sees the empty form again.
  if p_edit_hash is not null then
    select jsonb_build_object(
      'name', attendee.display_name,
      'email', attendee.email,
      'response_status', attendee.response_status
    )
    into guest
    from public.event_attendees as attendee
    where attendee.event_id = event_row.id
      and attendee.source = 'link'
      and attendee.edit_token_hash = p_edit_hash;
  end if;

  return jsonb_build_object(
    'title', event_row.title,
    'description', event_row.description,
    'location', event_row.location,
    'status', event_row.status,
    'is_all_day', event_row.is_all_day,
    'starts_at', event_row.starts_at,
    'ends_at', event_row.ends_at,
    'starts_on', event_row.starts_on,
    'ends_on', event_row.ends_on,
    'event_time_zone', event_row.event_time_zone,
    -- So the page can say the event repeats, instead of showing only the first occurrence's date.
    'recurrence_rule', event_row.recurrence_rule,
    'organizer_name', organizer_name,
    'guest', guest
  );
end;
$function$;

-- Saves a new guest's response. The backend generates the guest's edit token and passes its hash in.
-- Returns {"attendee_id": ..., "response_status": ...}.
create function public.invite_respond (
  p_link_hash text,
  p_name      text,
  p_email     text,
  p_response  text,
  p_edit_hash text
)
  returns jsonb
  language plpgsql
  volatile
  security definer
  set search_path to ''
  as $function$
declare
  event_row public.events;
  guest_name text := btrim(p_name);
  guest_email text := lower(btrim(p_email));
  new_attendee_id uuid;
begin
  event_row := public.resolve_invite_link(p_link_hash);

  if guest_name is null
    or char_length(guest_name) not between 1 and 100
    or guest_name ~ '[[:cntrl:]]' then
    raise exception using errcode = 'PT400', message = 'invalid_name';
  end if;

  -- A light check: something, an @, then a domain with a dot in it. No spaces or control characters.
  if guest_email is null
    or char_length(guest_email) > 254
    or guest_email !~ '^[^@[:space:][:cntrl:]]+@[^@[:space:][:cntrl:]]+\.[^@[:space:][:cntrl:]]+$' then
    raise exception using errcode = 'PT400', message = 'invalid_email';
  end if;

  -- Guests must pick an answer, so needs_action isn't allowed. 'tentative' is the guest's Maybe.
  if p_response is null or p_response not in ('accepted', 'tentative', 'declined') then
    raise exception using errcode = 'PT400', message = 'invalid_response';
  end if;

  if p_edit_hash is null or p_edit_hash !~ '^[0-9a-f]{64}$' then
    raise exception using errcode = 'PT400', message = 'invalid_edit_token';
  end if;

  -- Lock the event so responses to it are saved one at a time. Otherwise two guests responding at the
  -- same moment could both pass the limit check below. reset_invite_link takes the same lock, so a reset
  -- also waits for, or is waited on by, a response. Then check the link again, because it or the event
  -- may have changed while this waited for the lock.
  perform 1
  from public.events as event_record
  where event_record.id = event_row.id
  for no key update;

  event_row := public.resolve_invite_link(p_link_hash);

  -- Responses can't be replaced by email: otherwise anyone who knew a guest's email could overwrite
  -- that guest's answer. The organizer can delete the old response instead.
  if exists (
    select 1
    from public.event_attendees as attendee
    where attendee.event_id = event_row.id
      and attendee.email = guest_email
  ) then
    raise exception using errcode = 'PT409', message = 'already_responded';
  end if;

  if (
    select count(*)
    from public.event_attendees as attendee
    where attendee.event_id = event_row.id
      and attendee.source = 'link'
  ) >= 200 then
    raise exception using errcode = 'PT409', message = 'invite_full';
  end if;

  insert into public.event_attendees (
    event_id,
    email,
    display_name,
    role,
    response_status,
    responded_at,
    source,
    edit_token_hash
  )
  values (
    event_row.id,
    guest_email,
    guest_name,
    'required',
    p_response,
    now(),
    'link',
    p_edit_hash
  )
  returning id into new_attendee_id;

  -- Never add the organizer's email here: anyone holding the link can call this function directly.
  return jsonb_build_object(
    'attendee_id', new_attendee_id,
    'response_status', p_response
  );
end;
$function$;

-- Changes the name and response of the guest whose edit token matches. The email can't be changed, so a
-- guest can't take over someone else's response. Returns the same shape as invite_respond.
create function public.invite_update_response (
  p_link_hash text,
  p_edit_hash text,
  p_name      text,
  p_response  text
)
  returns jsonb
  language plpgsql
  volatile
  security definer
  set search_path to ''
  as $function$
declare
  event_row public.events;
  guest_name text := btrim(p_name);
  updated_attendee_id uuid;
begin
  event_row := public.resolve_invite_link(p_link_hash);

  if guest_name is null
    or char_length(guest_name) not between 1 and 100
    or guest_name ~ '[[:cntrl:]]' then
    raise exception using errcode = 'PT400', message = 'invalid_name';
  end if;

  if p_response is null or p_response not in ('accepted', 'tentative', 'declined') then
    raise exception using errcode = 'PT400', message = 'invalid_response';
  end if;

  -- A missing or malformed edit token matches no row, so it ends up as not_found below.
  update public.event_attendees as attendee
  set display_name = guest_name,
      response_status = p_response,
      responded_at = now()
  where attendee.event_id = event_row.id
    and attendee.source = 'link'
    and attendee.edit_token_hash = p_edit_hash
  returning attendee.id into updated_attendee_id;

  if not found then
    raise exception using errcode = 'PT404', message = 'not_found';
  end if;

  return jsonb_build_object(
    'attendee_id', updated_attendee_id,
    'response_status', p_response
  );
end;
$function$;


-- 4. Who may run them --------------------------------------------------------------------------------

-- Supabase lets anon, authenticated and service_role run every new function in public, so take that
-- away first. The backend calls the guest functions with the publishable key and no Authorization
-- header, which PostgREST runs as anon. Signed-in users never need them.
revoke execute on function public.resolve_invite_link(text) from public, anon, authenticated;

revoke execute on function public.invite_get(text, text) from public, anon, authenticated;
grant execute on function public.invite_get(text, text) to anon;

revoke execute on function public.invite_respond(text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.invite_respond(text, text, text, text, text) to anon;

revoke execute on function public.invite_update_response(text, text, text, text) from public, anon, authenticated;
grant execute on function public.invite_update_response(text, text, text, text) to anon;
