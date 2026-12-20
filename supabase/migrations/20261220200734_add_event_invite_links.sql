-- Invite links: one shareable link per event. See docs/invitation_plan.md.

create table public.event_invite_links (
  id         uuid        not null default gen_random_uuid(),
  event_id   uuid        not null,
  token_hash text        not null,
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  constraint event_invite_links_pkey primary key (id),
  constraint event_invite_links_event_id_fkey
    foreign key (event_id) references public.events (id) on delete cascade,
  -- The backend sends the hex SHA-256 of the token. This also rejects a raw token sent by mistake.
  constraint event_invite_links_token_hash_format_check check (token_hash ~ '^[0-9a-f]{64}$')
);

-- At most one active link per event.
create unique index event_invite_links_active_event_key
  on public.event_invite_links using btree (event_id)
  where revoked_at is null;

-- Guests are looked up by the hash of the token in their URL.
create unique index event_invite_links_token_hash_key
  on public.event_invite_links using btree (token_hash);

alter table public.event_invite_links enable row level security;

-- Only the event's owner (the owner of its calendar) can read, create and revoke its links.
create policy "event_invite_links_owner_all" on public.event_invite_links
  for all
  to authenticated
  using (exists (
    select 1
    from public.events as event_record
      join public.calendars as calendar_record on calendar_record.id = event_record.calendar_id
      join public.profiles as profile_record on profile_record.id = calendar_record.owner_profile_id
    where event_record.id = event_invite_links.event_id
      and event_record.deleted_at is null
      and calendar_record.owner_profile_id = auth.uid()
      and calendar_record.deleted_at is null
      and profile_record.deleted_at is null
  ))
  with check (exists (
    select 1
    from public.events as event_record
      join public.calendars as calendar_record on calendar_record.id = event_record.calendar_id
      join public.profiles as profile_record on profile_record.id = calendar_record.owner_profile_id
    where event_record.id = event_invite_links.event_id
      and event_record.deleted_at is null
      and calendar_record.owner_profile_id = auth.uid()
      and calendar_record.deleted_at is null
      and profile_record.deleted_at is null
  ));

-- Links are revoked, never edited or deleted: a client may set only event_id and token_hash when
-- creating one, and only revoked_at afterwards. Guests never touch this table directly.
revoke all on table public.event_invite_links from anon, authenticated;
grant select on table public.event_invite_links to authenticated;
grant insert (event_id, token_hash) on table public.event_invite_links to authenticated;
grant update (revoked_at) on table public.event_invite_links to authenticated;

-- Revokes the event's active link, if any, and creates a new one in a single transaction, so a failure
-- can't leave the event without a link. It runs with the caller's rights, so RLS limits it to the event's
-- owner. The backend generates the token and sends only its hash.
-- Returns {"created_at": ...}, or null if the caller can't see the event.
create or replace function public.reset_invite_link (
  p_event_id   uuid,
  p_token_hash text
)
  returns jsonb
  language plpgsql
  security invoker
  set search_path to ''
  as $function$
declare
  new_created_at timestamptz;
begin
  -- Lock the event so concurrent resets of it run one after the other instead of colliding on the
  -- active-link index. RLS hides events the caller doesn't own, so this also checks ownership.
  -- "no key update" is the weakest lock that does this, so it doesn't block inserts that only
  -- reference the event, such as new attendees.
  perform 1
  from public.events as event_record
  where event_record.id = p_event_id
    and event_record.deleted_at is null
  for no key update;

  if not found then
    return null;
  end if;

  update public.event_invite_links as invite_link
  set revoked_at = statement_timestamp()
  where invite_link.event_id = p_event_id
    and invite_link.revoked_at is null;

  insert into public.event_invite_links (event_id, token_hash)
  values (p_event_id, p_token_hash)
  returning created_at into new_created_at;

  return jsonb_build_object('created_at', new_created_at);
end;
$function$;

revoke all on function public.reset_invite_link(uuid, text) from public, anon;
grant execute on function public.reset_invite_link(uuid, text) to authenticated;
