SET local check_function_bodies = off;

CREATE TABLE "public"."audit_log" (
  "id"               uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "actor_profile_id" uuid,
  "action"           character varying(80)    NOT NULL,
  "entity_type"      character varying(80)    NOT NULL,
  "entity_id"        uuid                     NOT NULL,
  "occurred_at"      timestamp with time zone NOT NULL DEFAULT now(),
  "metadata"         jsonb                    NOT NULL DEFAULT '{}'::jsonb,
  CONSTRAINT "audit_log_action_not_blank_check" CHECK ((btrim((action)::text) <> ''::text)),
  CONSTRAINT "audit_log_entity_type_not_blank_check" CHECK ((btrim((entity_type)::text) <> ''::text)),
  CONSTRAINT "audit_log_pkey" PRIMARY KEY (id)
);

ALTER TABLE "public"."audit_log"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."audit_log" FROM "anon", "authenticated";

CREATE TABLE "public"."availability_blocks" (
  "id"         uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "profile_id" uuid                     NOT NULL,
  "kind"       character varying(20)    NOT NULL,
  "starts_at"  timestamp with time zone NOT NULL,
  "ends_at"    timestamp with time zone NOT NULL,
  "time_zone"  character varying(64),
  "note"       character varying(500),
  "created_at" timestamp with time zone NOT NULL DEFAULT now(),
  "updated_at" timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "availability_blocks_interval_check" CHECK ((ends_at > starts_at)),
  CONSTRAINT "availability_blocks_kind_check" CHECK (((kind)::text = ANY ((ARRAY['available'::character varying, 'unavailable'::character varying])::text[]))),
  CONSTRAINT "availability_blocks_pkey" PRIMARY KEY (id)
);

ALTER TABLE "public"."availability_blocks"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."availability_blocks" FROM "anon";

CREATE TABLE "public"."availability_rules" (
  "id"                uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "profile_id"        uuid                     NOT NULL,
  "weekday"           smallint                 NOT NULL,
  "starts_local_time" time without time zone   NOT NULL,
  "ends_local_time"   time without time zone   NOT NULL,
  "time_zone"         character varying(64)    NOT NULL DEFAULT 'Etc/UTC'::character varying,
  "effective_from"    date,
  "effective_until"   date,
  "created_at"        timestamp with time zone NOT NULL DEFAULT now(),
  "updated_at"        timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "availability_rules_effective_range_check" CHECK (((effective_from IS NULL) OR (effective_until IS NULL) OR (effective_until > effective_from))),
  CONSTRAINT "availability_rules_interval_check" CHECK ((ends_local_time > starts_local_time)),
  CONSTRAINT "availability_rules_pkey" PRIMARY KEY (id),
  CONSTRAINT "availability_rules_weekday_check" CHECK (((weekday >= 1) AND (weekday <= 7)))
);

ALTER TABLE "public"."availability_rules"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."availability_rules" FROM "anon";

CREATE TABLE "public"."calendars" (
  "id"                   uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "owner_profile_id"     uuid                     NOT NULL,
  "name"                 character varying(160)   NOT NULL,
  "description"          text,
  "color"                character varying(9),
  "time_zone"            character varying(64)    NOT NULL DEFAULT 'Etc/UTC'::character varying,
  "default_event_access" character varying(20)    NOT NULL DEFAULT 'private'::character varying,
  "created_at"           timestamp with time zone NOT NULL DEFAULT now(),
  "updated_at"           timestamp with time zone NOT NULL DEFAULT now(),
  "deleted_at"           timestamp with time zone,
  CONSTRAINT "calendars_default_event_access_check" CHECK (((default_event_access)::text = ANY ((ARRAY['private'::character varying, 'invitees'::character varying])::text[]))),
  CONSTRAINT "calendars_name_not_blank_check" CHECK ((btrim((name)::text) <> ''::text)),
  CONSTRAINT "calendars_pkey" PRIMARY KEY (id)
);

ALTER TABLE "public"."calendars"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."calendars" FROM "anon";

CREATE TABLE "public"."event_attendees" (
  "id"              uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "event_id"        uuid                     NOT NULL,
  "profile_id"      uuid,
  "email"           text,
  "display_name"    character varying(160),
  "role"            character varying(20)    NOT NULL DEFAULT 'required'::character varying,
  "response_status" character varying(20)    NOT NULL DEFAULT 'needs_action'::character varying,
  "responded_at"    timestamp with time zone,
  "invited_at"      timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "event_attendees_email_normalized_check" CHECK (((email IS NULL) OR ((email = lower(btrim(email))) AND (btrim(email) <> ''::text)))),
  CONSTRAINT "event_attendees_identity_check" CHECK (((profile_id IS NOT NULL) OR (email IS NOT NULL))),
  CONSTRAINT "event_attendees_pkey" PRIMARY KEY (id),
  CONSTRAINT "event_attendees_response_status_check"
    CHECK
    (((response_status)::text = ANY ((ARRAY['needs_action'::character varying, 'accepted'::character varying, 'declined'::character varying, 'tentative'::character
    varying])::text[]))),
  CONSTRAINT "event_attendees_role_check"
    CHECK (((role)::text = ANY ((ARRAY['organizer'::character varying, 'required'::character varying, 'optional'::character varying, 'resource'::character varying])::text[])))
);

ALTER TABLE "public"."event_attendees"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."event_attendees" FROM "anon";

CREATE TABLE "public"."event_invitations" (
  "id"                uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "event_attendee_id" uuid                     NOT NULL,
  "token_digest"      text                     NOT NULL,
  "scope"             character varying(20)    NOT NULL DEFAULT 'event_details'::character varying,
  "expires_at"        timestamp with time zone,
  "revoked_at"        timestamp with time zone,
  "last_viewed_at"    timestamp with time zone,
  "sent_at"           timestamp with time zone,
  "created_at"        timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "event_invitations_pkey" PRIMARY KEY (id),
  CONSTRAINT "event_invitations_scope_check" CHECK (((scope)::text = 'event_details'::text)),
  CONSTRAINT "event_invitations_token_digest_key" UNIQUE (token_digest),
  CONSTRAINT "event_invitations_token_digest_not_blank_check" CHECK ((btrim(token_digest) <> ''::text))
);

ALTER TABLE "public"."event_invitations"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."event_invitations" FROM "anon", "authenticated";

CREATE TABLE "public"."event_locations" (
  "id"                    uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "event_id"              uuid                     NOT NULL,
  "kind"                  character varying(20)    NOT NULL,
  "host_label"            character varying(500),
  "host_address"          text,
  "google_place_id"       text,
  "place_id_refreshed_at" timestamp with time zone,
  "host_confirmed_at"     timestamp with time zone,
  "created_at"            timestamp with time zone NOT NULL DEFAULT now(),
  "updated_at"            timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "event_locations_event_id_key" UNIQUE (event_id),
  CONSTRAINT "event_locations_google_place_id_check" CHECK ((((kind)::text <> 'google_place'::text) OR (NULLIF(btrim(google_place_id), ''::text) IS NOT NULL))),
  CONSTRAINT "event_locations_kind_check" CHECK (((kind)::text = ANY ((ARRAY['manual'::character varying, 'google_place'::character varying])::text[]))),
  CONSTRAINT "event_locations_manual_label_check" CHECK ((((kind)::text <> 'manual'::text) OR (NULLIF(btrim((host_label)::text), ''::text) IS NOT NULL))),
  CONSTRAINT "event_locations_pkey" PRIMARY KEY (id)
);

ALTER TABLE "public"."event_locations"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."event_locations" FROM "anon";

CREATE TABLE "public"."event_occurrence_overrides" (
  "id"                    uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "event_id"              uuid                     NOT NULL,
  "original_starts_at"    timestamp with time zone,
  "original_starts_on"    date,
  "is_cancelled"          boolean                  NOT NULL DEFAULT false,
  "title"                 character varying(500),
  "description"           text,
  "location"              character varying(500),
  "conference_url"        text,
  "starts_at"             timestamp with time zone,
  "ends_at"               timestamp with time zone,
  "starts_on"             date,
  "ends_on"               date,
  "event_time_zone"       character varying(64),
  "updated_by_profile_id" uuid                     NOT NULL,
  "created_at"            timestamp with time zone NOT NULL DEFAULT now(),
  "updated_at"            timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "event_occurrence_overrides_event_original_starts_at_key" UNIQUE (event_id, original_starts_at),
  CONSTRAINT "event_occurrence_overrides_event_original_starts_on_key" UNIQUE (event_id, original_starts_on),
  CONSTRAINT "event_occurrence_overrides_original_key_check" CHECK ((((original_starts_at IS
    NOT NULL) AND (original_starts_on IS NULL)) OR ((original_starts_at IS NULL) AND (original_starts_on IS NOT NULL)))),
  CONSTRAINT "event_occurrence_overrides_pkey" PRIMARY KEY (id),
  CONSTRAINT "event_occurrence_overrides_replacement_shape_check"
    CHECK ((((starts_at IS NULL) AND (ends_at IS NULL) AND (starts_on IS NULL) AND (ends_on IS NULL)) OR ((starts_at IS NOT NULL) AND (ends_at IS
    NOT NULL) AND (starts_on IS NULL) AND (ends_on IS NULL) AND (ends_at > starts_at)) OR ((starts_on IS NOT NULL) AND (ends_on IS
    NOT NULL) AND (starts_at IS NULL) AND (ends_at IS NULL) AND (ends_on > starts_on))))
);

ALTER TABLE "public"."event_occurrence_overrides"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."event_occurrence_overrides" FROM "anon";

CREATE TABLE "public"."event_reminders" (
  "id"                   uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "event_id"             uuid                     NOT NULL,
  "recipient_profile_id" uuid                     NOT NULL,
  "channel"              character varying(20)    NOT NULL DEFAULT 'in_app'::character varying,
  "minutes_before"       integer                  NOT NULL,
  "created_at"           timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "event_reminders_channel_check" CHECK (((channel)::text = ANY ((ARRAY['in_app'::character varying, 'email'::character varying, 'push'::character varying])::text[]))),
  CONSTRAINT "event_reminders_delivery_key" UNIQUE (event_id, recipient_profile_id, channel, minutes_before),
  CONSTRAINT "event_reminders_minutes_before_check" CHECK (((minutes_before >= 0) AND (minutes_before <= 525600))),
  CONSTRAINT "event_reminders_pkey" PRIMARY KEY (id)
);

ALTER TABLE "public"."event_reminders"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."event_reminders" FROM "anon";

CREATE TABLE "public"."events" (
  "id"                    uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "calendar_id"           uuid                     NOT NULL,
  "created_by_profile_id" uuid                     NOT NULL,
  "title"                 character varying(500)   NOT NULL,
  "description"           text,
  "location"              character varying(500),
  "conference_url"        text,
  "status"                character varying(20)    NOT NULL DEFAULT 'confirmed'::character varying,
  "busy_status"           character varying(20)    NOT NULL DEFAULT 'busy'::character varying,
  "access_scope"          character varying(20)    NOT NULL DEFAULT 'private'::character varying,
  "is_all_day"            boolean                  NOT NULL DEFAULT false,
  "starts_at"             timestamp with time zone,
  "ends_at"               timestamp with time zone,
  "starts_on"             date,
  "ends_on"               date,
  "event_time_zone"       character varying(64),
  "recurrence_rule"       text,
  "recurrence_revision"   integer                  NOT NULL DEFAULT 0,
  "sequence"              integer                  NOT NULL DEFAULT 0,
  "row_version"           integer                  NOT NULL DEFAULT 0,
  "created_at"            timestamp with time zone NOT NULL DEFAULT now(),
  "updated_at"            timestamp with time zone NOT NULL DEFAULT now(),
  "deleted_at"            timestamp with time zone,
  CONSTRAINT "events_access_scope_check" CHECK (((access_scope)::text = ANY ((ARRAY['private'::character varying, 'invitees'::character varying])::text[]))),
  CONSTRAINT "events_busy_status_check"
    CHECK (((busy_status)::text = ANY ((ARRAY['busy'::character varying, 'free'::character varying, 'out_of_office'::character varying])::text[]))),
  CONSTRAINT "events_pkey" PRIMARY KEY (id),
  CONSTRAINT "events_recurrence_revision_nonnegative_check" CHECK ((recurrence_revision >= 0)),
  CONSTRAINT "events_row_version_nonnegative_check" CHECK ((row_version >= 0)),
  CONSTRAINT "events_sequence_nonnegative_check" CHECK ((sequence >= 0)),
  CONSTRAINT "events_status_check" CHECK (((status)::text = ANY ((ARRAY['confirmed'::character varying, 'cancelled'::character varying])::text[]))),
  CONSTRAINT "events_temporal_shape_check" CHECK ((((is_all_day = false) AND (starts_at IS NOT NULL) AND (ends_at IS
    NOT NULL) AND (starts_on IS NULL) AND (ends_on IS NULL) AND (ends_at > starts_at)) OR ((is_all_day = true) AND (starts_on IS NOT NULL) AND (ends_on IS
    NOT NULL) AND (starts_at IS NULL) AND (ends_at IS NULL) AND (ends_on > starts_on)))),
  CONSTRAINT "events_timed_requires_time_zone_check" CHECK ((is_all_day OR (event_time_zone IS NOT NULL))),
  CONSTRAINT "events_title_not_blank_check" CHECK ((btrim((title)::text) <> ''::text))
);

ALTER TABLE "public"."events"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."events" FROM "anon";

CREATE TABLE "public"."notification_deliveries" (
  "id"                   uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "event_id"             uuid,
  "recipient_profile_id" uuid,
  "recipient_email"      text,
  "channel"              character varying(20)    NOT NULL,
  "kind"                 character varying(20)    NOT NULL,
  "scheduled_for"        timestamp with time zone NOT NULL,
  "sent_at"              timestamp with time zone,
  "status"               character varying(20)    NOT NULL DEFAULT 'pending'::character varying,
  "provider_message_id"  text,
  "last_error"           text,
  "created_at"           timestamp with time zone NOT NULL DEFAULT now(),
  "updated_at"           timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "notification_deliveries_channel_not_blank_check" CHECK ((btrim((channel)::text) <> ''::text)),
  CONSTRAINT "notification_deliveries_email_normalized_check"
    CHECK (((recipient_email IS NULL) OR ((recipient_email = lower(btrim(recipient_email))) AND (btrim(recipient_email) <> ''::text)))),
  CONSTRAINT "notification_deliveries_kind_not_blank_check" CHECK ((btrim((kind)::text) <> ''::text)),
  CONSTRAINT "notification_deliveries_pkey" PRIMARY KEY (id),
  CONSTRAINT "notification_deliveries_status_check"
    CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'sent'::character varying, 'failed'::character varying, 'cancelled'::character varying])::text[])))
);

ALTER TABLE "public"."notification_deliveries"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."notification_deliveries" FROM "anon", "authenticated";

CREATE TABLE "public"."outbox_messages" (
  "id"             uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "aggregate_type" character varying(80)    NOT NULL,
  "aggregate_id"   uuid                     NOT NULL,
  "event_type"     character varying(80)    NOT NULL,
  "payload"        jsonb                    NOT NULL DEFAULT '{}'::jsonb,
  "occurred_at"    timestamp with time zone NOT NULL DEFAULT now(),
  "processed_at"   timestamp with time zone,
  "attempt_count"  integer                  NOT NULL DEFAULT 0,
  "last_error"     text,
  CONSTRAINT "outbox_messages_aggregate_type_not_blank_check" CHECK ((btrim((aggregate_type)::text) <> ''::text)),
  CONSTRAINT "outbox_messages_attempt_count_nonnegative_check" CHECK ((attempt_count >= 0)),
  CONSTRAINT "outbox_messages_event_type_not_blank_check" CHECK ((btrim((event_type)::text) <> ''::text)),
  CONSTRAINT "outbox_messages_pkey" PRIMARY KEY (id)
);

ALTER TABLE "public"."outbox_messages"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."outbox_messages" FROM "anon", "authenticated";

CREATE TABLE "public"."profiles" (
  "id"                    uuid                     NOT NULL,
  "email"                 text,
  "display_name"          character varying(120)   NOT NULL,
  "time_zone"             character varying(64)    NOT NULL DEFAULT 'Etc/UTC'::character varying,
  "locale"                character varying(16),
  "deletion_requested_at" timestamp with time zone,
  "purge_after"           timestamp with time zone,
  "created_at"            timestamp with time zone NOT NULL DEFAULT now(),
  "updated_at"            timestamp with time zone NOT NULL DEFAULT now(),
  "deleted_at"            timestamp with time zone,
  CONSTRAINT "profiles_display_name_not_blank_check" CHECK ((btrim((display_name)::text) <> ''::text)),
  CONSTRAINT "profiles_email_normalized_check" CHECK (((email IS NULL) OR ((email = lower(btrim(email))) AND (btrim(email) <> ''::text)))),
  CONSTRAINT "profiles_pkey" PRIMARY KEY (id)
);

ALTER TABLE "public"."profiles"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."profiles" FROM "anon";

CREATE OR REPLACE FUNCTION public.add_event_creator_as_organizer()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO ''
  AS $function$
begin
  insert into public.event_attendees (
    event_id,
    profile_id,
    role,
    response_status
  )
  values (
    new.id,
    new.created_by_profile_id,
    'organizer',
    'accepted'
  );

  return new;
end;
$function$;

REVOKE ALL ON FUNCTION "public"."add_event_creator_as_organizer"() FROM PUBLIC, "anon", "authenticated", "service_role";

CREATE OR REPLACE FUNCTION public.handle_auth_user_email_change()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO ''
  AS $function$
begin
  update public.profiles
  set email = lower(nullif(btrim(new.email), ''))
  where id = new.id;

  return new;
end;
$function$;

REVOKE ALL ON FUNCTION "public"."handle_auth_user_email_change"() FROM PUBLIC, "anon", "authenticated", "service_role";

CREATE OR REPLACE FUNCTION public.handle_event_deactivation()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO ''
  AS $function$
begin
  if (new.status = 'cancelled' and old.status <> 'cancelled')
    or (new.deleted_at is not null and old.deleted_at is null) then
    update public.event_invitations as invitation
    set revoked_at = now()
    from public.event_attendees as attendee
    where invitation.event_attendee_id = attendee.id
      and attendee.event_id = new.id
      and invitation.revoked_at is null;

    update public.notification_deliveries
    set status = 'cancelled'
    where event_id = new.id
      and status = 'pending';
  end if;

  return new;
end;
$function$;

REVOKE ALL ON FUNCTION "public"."handle_event_deactivation"() FROM PUBLIC, "anon", "authenticated", "service_role";

CREATE OR REPLACE FUNCTION public.handle_new_user()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO ''
  AS $function$
begin
  insert into public.profiles (
    id,
    email,
    display_name,
    time_zone,
    locale
  )
  values (
    new.id,
    lower(nullif(btrim(new.email), '')),
    coalesce(
      nullif(left(btrim(new.raw_user_meta_data ->> 'display_name'), 120), ''),
      nullif(left(btrim(new.raw_user_meta_data ->> 'full_name'), 120), ''),
      nullif(left(split_part(coalesce(new.email, ''), '@', 1), 120), ''),
      'New user'
    ),
    public.valid_time_zone_or_utc(new.raw_user_meta_data ->> 'time_zone'),
    nullif(left(btrim(new.raw_user_meta_data ->> 'locale'), 16), '')
  )
  on conflict (id) do nothing;

  return new;
end;
$function$;

REVOKE ALL ON FUNCTION "public"."handle_new_user"() FROM PUBLIC, "anon", "authenticated", "service_role";

CREATE OR REPLACE FUNCTION public.is_valid_time_zone (
  candidate text
)
  RETURNS boolean
  LANGUAGE sql
  STABLE
  SET search_path TO 'pg_catalog'
  AS $function$
  select candidate is not null
    and candidate = btrim(candidate)
    and exists (
      select 1
      from pg_catalog.pg_timezone_names as zone_name
      where zone_name.name = candidate
    );
$function$;

CREATE OR REPLACE FUNCTION public.require_next_event_row_version()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SET search_path TO 'pg_catalog'
  AS $function$
begin
  if new.row_version <> old.row_version + 1 then
    raise exception using
      errcode = '40001',
      message = 'event row_version must advance by exactly one';
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_updated_at()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SET search_path TO 'pg_catalog'
  AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.soft_delete_calendar (
  p_calendar_id uuid
)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO ''
  AS $function$
declare
  deleted_timestamp timestamptz := statement_timestamp();
  affected_rows integer;
begin
  update public.calendars as calendar
  set deleted_at = deleted_timestamp
  where calendar.id = p_calendar_id
    and calendar.owner_profile_id = auth.uid()
    and calendar.deleted_at is null
    and exists (
      select 1
      from public.profiles as profile
      where profile.id = auth.uid()
        and profile.deleted_at is null
    );

  get diagnostics affected_rows = row_count;

  if affected_rows <> 1 then
    return null;
  end if;

  return jsonb_build_object('deleted_at', deleted_timestamp);
end;
$function$;

REVOKE ALL ON FUNCTION "public"."soft_delete_calendar"(uuid) FROM PUBLIC, "anon";

CREATE OR REPLACE FUNCTION public.valid_time_zone_or_utc (
  candidate text
)
  RETURNS character varying
  LANGUAGE sql
  STABLE
  SET search_path TO 'pg_catalog'
  AS $function$
  select case
    when public.is_valid_time_zone(left(btrim(candidate), 64))
      then left(btrim(candidate), 64)::varchar(64)
    else 'Etc/UTC'::varchar(64)
  end;
$function$;

ALTER TABLE "public"."event_invitations"
  ADD CONSTRAINT "event_invitations_event_attendee_id_fkey" FOREIGN KEY (event_attendee_id) REFERENCES public.event_attendees(id) ON DELETE CASCADE;

ALTER TABLE "public"."events"
  ADD CONSTRAINT "events_calendar_id_fkey" FOREIGN KEY (calendar_id) REFERENCES public.calendars(id) ON DELETE CASCADE;

ALTER TABLE "public"."event_attendees"
  ADD CONSTRAINT "event_attendees_event_id_fkey" FOREIGN KEY (event_id) REFERENCES public.events(id) ON DELETE CASCADE;

ALTER TABLE "public"."event_locations"
  ADD CONSTRAINT "event_locations_event_id_fkey" FOREIGN KEY (event_id) REFERENCES public.events(id) ON DELETE CASCADE;

ALTER TABLE "public"."event_occurrence_overrides"
  ADD CONSTRAINT "event_occurrence_overrides_event_id_fkey" FOREIGN KEY (event_id) REFERENCES public.events(id) ON DELETE CASCADE;

ALTER TABLE "public"."event_reminders"
  ADD CONSTRAINT "event_reminders_event_id_fkey" FOREIGN KEY (event_id) REFERENCES public.events(id) ON DELETE CASCADE;

ALTER TABLE "public"."notification_deliveries"
  ADD CONSTRAINT "notification_deliveries_event_id_fkey" FOREIGN KEY (event_id) REFERENCES public.events(id) ON DELETE CASCADE;

ALTER TABLE "public"."profiles"
  ADD CONSTRAINT "profiles_id_fkey" FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE "public"."audit_log"
  ADD CONSTRAINT "audit_log_actor_profile_id_fkey" FOREIGN KEY (actor_profile_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE "public"."availability_blocks"
  ADD CONSTRAINT "availability_blocks_profile_id_fkey" FOREIGN KEY (profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE "public"."availability_rules"
  ADD CONSTRAINT "availability_rules_profile_id_fkey" FOREIGN KEY (profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE "public"."calendars"
  ADD CONSTRAINT "calendars_owner_profile_id_fkey" FOREIGN KEY (owner_profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE "public"."event_attendees"
  ADD CONSTRAINT "event_attendees_profile_id_fkey" FOREIGN KEY (profile_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE "public"."event_occurrence_overrides"
  ADD CONSTRAINT "event_occurrence_overrides_updated_by_profile_id_fkey" FOREIGN KEY (updated_by_profile_id) REFERENCES public.profiles(id);

ALTER TABLE "public"."event_reminders"
  ADD CONSTRAINT "event_reminders_recipient_profile_id_fkey" FOREIGN KEY (recipient_profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE "public"."events"
  ADD CONSTRAINT "events_created_by_profile_id_fkey" FOREIGN KEY (created_by_profile_id) REFERENCES public.profiles(id);

ALTER TABLE "public"."notification_deliveries"
  ADD CONSTRAINT "notification_deliveries_recipient_profile_id_fkey" FOREIGN KEY (recipient_profile_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

CREATE INDEX audit_log_entity_history_idx ON public.audit_log USING btree (entity_type, entity_id, occurred_at DESC);

CREATE INDEX availability_blocks_profile_interval_idx ON public.availability_blocks USING btree (profile_id, starts_at, ends_at);

CREATE INDEX availability_rules_profile_weekday_idx ON public.availability_rules USING btree (profile_id, weekday);

CREATE INDEX calendars_owner_profile_active_idx ON public.calendars USING btree (owner_profile_id)
  WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX event_attendees_event_email_lower_key ON public.event_attendees USING btree (event_id, lower(email))
  WHERE ((profile_id IS NULL) AND (email IS NOT NULL));

CREATE INDEX event_attendees_event_id_idx ON public.event_attendees USING btree (event_id);

CREATE UNIQUE INDEX event_attendees_event_profile_key ON public.event_attendees USING btree (event_id, profile_id)
  WHERE (profile_id IS NOT NULL);

CREATE INDEX event_invitations_active_token_digest_idx ON public.event_invitations USING btree (token_digest)
  WHERE (revoked_at IS NULL);

CREATE INDEX event_reminders_event_id_idx ON public.event_reminders USING btree (event_id);

CREATE INDEX events_active_all_day_calendar_starts_on_idx ON public.events USING btree (calendar_id, starts_on)
  WHERE ((deleted_at IS NULL) AND (is_all_day = true));

CREATE INDEX events_active_timed_calendar_starts_at_idx ON public.events USING btree (calendar_id, starts_at)
  WHERE ((deleted_at IS NULL) AND (is_all_day = false));

CREATE INDEX notification_deliveries_pending_scheduled_for_idx ON public.notification_deliveries USING btree (scheduled_for)
  WHERE ((status)::text = 'pending'::text);

CREATE INDEX outbox_messages_unprocessed_occurred_at_idx ON public.outbox_messages USING btree (occurred_at)
  WHERE (processed_at IS NULL);

CREATE UNIQUE INDEX profiles_active_email_lower_key ON public.profiles USING btree (lower(email))
  WHERE ((email IS NOT NULL) AND (deleted_at IS NULL));

CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user();

CREATE TRIGGER on_auth_user_email_updated
  AFTER UPDATE OF email ON auth.users
  FOR EACH ROW
  WHEN (((old.email)::text IS DISTINCT FROM (new.email)::text))
  EXECUTE FUNCTION public.handle_auth_user_email_change();

CREATE TRIGGER availability_blocks_set_updated_at
  BEFORE UPDATE ON public.availability_blocks
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER availability_rules_set_updated_at
  BEFORE UPDATE ON public.availability_rules
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER calendars_set_updated_at
  BEFORE UPDATE ON public.calendars
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER event_locations_set_updated_at
  BEFORE UPDATE ON public.event_locations
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER event_occurrence_overrides_set_updated_at
  BEFORE UPDATE ON public.event_occurrence_overrides
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER events_add_creator_as_organizer
  AFTER INSERT ON public.events
  FOR EACH ROW
  EXECUTE FUNCTION public.add_event_creator_as_organizer();

CREATE TRIGGER events_require_next_row_version
  BEFORE UPDATE ON public.events
  FOR EACH ROW
  EXECUTE FUNCTION public.require_next_event_row_version();

CREATE TRIGGER events_revoke_links_on_deactivation
  AFTER UPDATE OF status, deleted_at ON public.events
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_event_deactivation();

CREATE TRIGGER events_set_updated_at
  BEFORE UPDATE ON public.events
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER notification_deliveries_set_updated_at
  BEFORE UPDATE ON public.notification_deliveries
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER profiles_set_updated_at
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE POLICY "availability_blocks_owner_all" ON "public"."availability_blocks"
  FOR ALL
  TO "authenticated"
  USING (((profile_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM public.profiles profile_record
  WHERE ((profile_record.id = auth.uid()) AND (profile_record.deleted_at IS NULL))))))
  WITH CHECK (((profile_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM public.profiles profile_record
  WHERE ((profile_record.id = auth.uid()) AND (profile_record.deleted_at IS NULL))))));

CREATE POLICY "availability_rules_owner_all" ON "public"."availability_rules"
  FOR ALL
  TO "authenticated"
  USING (((profile_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM public.profiles profile_record
  WHERE ((profile_record.id = auth.uid()) AND (profile_record.deleted_at IS NULL))))))
  WITH CHECK (((profile_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM public.profiles profile_record
  WHERE ((profile_record.id = auth.uid()) AND (profile_record.deleted_at IS NULL))))));

CREATE POLICY "calendars_insert_own_active" ON "public"."calendars"
  FOR INSERT
  TO "authenticated"
  WITH CHECK (((owner_profile_id = auth.uid()) AND (deleted_at IS NULL) AND (EXISTS ( SELECT 1
   FROM public.profiles profile_record
  WHERE ((profile_record.id = auth.uid()) AND (profile_record.deleted_at IS NULL))))));

CREATE POLICY "calendars_select_own_active" ON "public"."calendars"
  FOR SELECT
  TO "authenticated"
  USING (((owner_profile_id = auth.uid()) AND (deleted_at IS NULL) AND (EXISTS ( SELECT 1
   FROM public.profiles profile_record
  WHERE ((profile_record.id = auth.uid()) AND (profile_record.deleted_at IS NULL))))));

CREATE POLICY "calendars_update_own_active" ON "public"."calendars"
  FOR UPDATE
  TO "authenticated"
  USING (((owner_profile_id = auth.uid()) AND (deleted_at IS NULL) AND (EXISTS ( SELECT 1
   FROM public.profiles profile_record
  WHERE ((profile_record.id = auth.uid()) AND (profile_record.deleted_at IS NULL))))))
  WITH CHECK (((owner_profile_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM public.profiles profile_record
  WHERE ((profile_record.id = auth.uid()) AND (profile_record.deleted_at IS NULL))))));

CREATE POLICY "event_attendees_owner_all" ON "public"."event_attendees"
  FOR ALL
  TO "authenticated"
  USING ((EXISTS ( SELECT 1
   FROM ((public.events event_record
     JOIN public.calendars calendar_record ON ((calendar_record.id = event_record.calendar_id)))
     JOIN public.profiles profile_record ON ((profile_record.id = calendar_record.owner_profile_id)))
  WHERE
    ((event_record.id = event_attendees.event_id) AND (event_record.deleted_at IS NULL) AND (calendar_record.owner_profile_id = auth.uid()) AND (calendar_record.deleted_at IS NULL)
    AND (profile_record.deleted_at IS NULL)))))
  WITH CHECK ((EXISTS ( SELECT 1
   FROM ((public.events event_record
     JOIN public.calendars calendar_record ON ((calendar_record.id = event_record.calendar_id)))
     JOIN public.profiles profile_record ON ((profile_record.id = calendar_record.owner_profile_id)))
  WHERE
    ((event_record.id = event_attendees.event_id) AND (event_record.deleted_at IS NULL) AND (calendar_record.owner_profile_id = auth.uid()) AND (calendar_record.deleted_at IS NULL)
    AND (profile_record.deleted_at IS NULL)))));

CREATE POLICY "event_locations_owner_all" ON "public"."event_locations"
  FOR ALL
  TO "authenticated"
  USING ((EXISTS ( SELECT 1
   FROM ((public.events event_record
     JOIN public.calendars calendar_record ON ((calendar_record.id = event_record.calendar_id)))
     JOIN public.profiles profile_record ON ((profile_record.id = calendar_record.owner_profile_id)))
  WHERE
    ((event_record.id = event_locations.event_id) AND (event_record.deleted_at IS NULL) AND (calendar_record.owner_profile_id = auth.uid()) AND (calendar_record.deleted_at IS NULL)
    AND (profile_record.deleted_at IS NULL)))))
  WITH CHECK ((EXISTS ( SELECT 1
   FROM ((public.events event_record
     JOIN public.calendars calendar_record ON ((calendar_record.id = event_record.calendar_id)))
     JOIN public.profiles profile_record ON ((profile_record.id = calendar_record.owner_profile_id)))
  WHERE
    ((event_record.id = event_locations.event_id) AND (event_record.deleted_at IS NULL) AND (calendar_record.owner_profile_id = auth.uid()) AND (calendar_record.deleted_at IS NULL)
    AND (profile_record.deleted_at IS NULL)))));

CREATE POLICY "event_occurrence_overrides_owner_all" ON "public"."event_occurrence_overrides"
  FOR ALL
  TO "authenticated"
  USING ((EXISTS ( SELECT 1
   FROM ((public.events event_record
     JOIN public.calendars calendar_record ON ((calendar_record.id = event_record.calendar_id)))
     JOIN public.profiles profile_record ON ((profile_record.id = calendar_record.owner_profile_id)))
  WHERE
    ((event_record.id = event_occurrence_overrides.event_id) AND (event_record.deleted_at IS NULL) AND (calendar_record.owner_profile_id = auth.uid()) AND
    (calendar_record.deleted_at IS NULL) AND (profile_record.deleted_at IS NULL)))))
  WITH CHECK (((updated_by_profile_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM ((public.events event_record
     JOIN public.calendars calendar_record ON ((calendar_record.id = event_record.calendar_id)))
     JOIN public.profiles profile_record ON ((profile_record.id = calendar_record.owner_profile_id)))
  WHERE
    ((event_record.id = event_occurrence_overrides.event_id) AND (event_record.deleted_at IS NULL) AND (calendar_record.owner_profile_id = auth.uid()) AND
    (calendar_record.deleted_at IS NULL) AND (profile_record.deleted_at IS NULL))))));

CREATE POLICY "event_reminders_owner_all" ON "public"."event_reminders"
  FOR ALL
  TO "authenticated"
  USING ((EXISTS ( SELECT 1
   FROM ((public.events event_record
     JOIN public.calendars calendar_record ON ((calendar_record.id = event_record.calendar_id)))
     JOIN public.profiles profile_record ON ((profile_record.id = calendar_record.owner_profile_id)))
  WHERE
    ((event_record.id = event_reminders.event_id) AND (event_record.deleted_at IS NULL) AND (calendar_record.owner_profile_id = auth.uid()) AND (calendar_record.deleted_at IS NULL)
    AND (profile_record.deleted_at IS NULL)))))
  WITH CHECK ((EXISTS ( SELECT 1
   FROM ((public.events event_record
     JOIN public.calendars calendar_record ON ((calendar_record.id = event_record.calendar_id)))
     JOIN public.profiles profile_record ON ((profile_record.id = calendar_record.owner_profile_id)))
  WHERE
    ((event_record.id = event_reminders.event_id) AND (event_record.deleted_at IS NULL) AND (calendar_record.owner_profile_id = auth.uid()) AND (calendar_record.deleted_at IS NULL)
    AND (profile_record.deleted_at IS NULL)))));

CREATE POLICY "events_insert_owner_active" ON "public"."events"
  FOR INSERT
  TO "authenticated"
  WITH CHECK (((created_by_profile_id = auth.uid()) AND (deleted_at IS NULL) AND (EXISTS ( SELECT 1
   FROM (public.calendars calendar_record
     JOIN public.profiles profile_record ON ((profile_record.id = calendar_record.owner_profile_id)))
  WHERE
    ((calendar_record.id = events.calendar_id) AND (calendar_record.owner_profile_id = auth.uid()) AND (calendar_record.deleted_at IS NULL) AND (profile_record.deleted_at IS
    NULL))))));

CREATE POLICY "events_select_owner_active" ON "public"."events"
  FOR SELECT
  TO "authenticated"
  USING (((deleted_at IS NULL) AND (EXISTS ( SELECT 1
   FROM (public.calendars calendar_record
     JOIN public.profiles profile_record ON ((profile_record.id = calendar_record.owner_profile_id)))
  WHERE
    ((calendar_record.id = events.calendar_id) AND (calendar_record.owner_profile_id = auth.uid()) AND (calendar_record.deleted_at IS NULL) AND (profile_record.deleted_at IS
    NULL))))));

CREATE POLICY "events_update_owner_active" ON "public"."events"
  FOR UPDATE
  TO "authenticated"
  USING (((deleted_at IS NULL) AND (EXISTS ( SELECT 1
   FROM (public.calendars calendar_record
     JOIN public.profiles profile_record ON ((profile_record.id = calendar_record.owner_profile_id)))
  WHERE
    ((calendar_record.id = events.calendar_id) AND (calendar_record.owner_profile_id = auth.uid()) AND (calendar_record.deleted_at IS NULL) AND (profile_record.deleted_at IS
    NULL))))))
  WITH CHECK (((created_by_profile_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM (public.calendars calendar_record
     JOIN public.profiles profile_record ON ((profile_record.id = calendar_record.owner_profile_id)))
  WHERE
    ((calendar_record.id = events.calendar_id) AND (calendar_record.owner_profile_id = auth.uid()) AND (calendar_record.deleted_at IS NULL) AND (profile_record.deleted_at IS
    NULL))))));

CREATE POLICY "profiles_select_own_active" ON "public"."profiles"
  FOR SELECT
  TO "authenticated"
  USING (((id = auth.uid()) AND (deleted_at IS NULL)));

CREATE POLICY "profiles_update_own_active" ON "public"."profiles"
  FOR UPDATE
  TO "authenticated"
  USING (((id = auth.uid()) AND (deleted_at IS NULL)))
  WITH CHECK (((id = auth.uid()) AND (deleted_at IS NULL)));

REVOKE ALL ON FUNCTION "public"."add_event_creator_as_organizer"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."add_event_creator_as_organizer"() TO "postgres";

REVOKE ALL ON FUNCTION "public"."handle_auth_user_email_change"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."handle_auth_user_email_change"() TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."handle_auth_user_email_change"() TO "supabase_auth_admin";

REVOKE ALL ON FUNCTION "public"."handle_event_deactivation"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."handle_event_deactivation"() TO "postgres";

REVOKE ALL ON FUNCTION "public"."handle_new_user"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."handle_new_user"() TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."handle_new_user"() TO "supabase_auth_admin";

GRANT EXECUTE ON FUNCTION "public"."is_valid_time_zone"(text) TO PUBLIC, "anon", "authenticated";

REVOKE ALL ON FUNCTION "public"."is_valid_time_zone"(text) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."is_valid_time_zone"(text) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."is_valid_time_zone"(text) TO "service_role";

GRANT EXECUTE ON FUNCTION "public"."require_next_event_row_version"() TO PUBLIC, "anon", "authenticated";

REVOKE ALL ON FUNCTION "public"."require_next_event_row_version"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."require_next_event_row_version"() TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."require_next_event_row_version"() TO "service_role";

GRANT EXECUTE ON FUNCTION "public"."set_updated_at"() TO PUBLIC, "anon", "authenticated";

REVOKE ALL ON FUNCTION "public"."set_updated_at"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."set_updated_at"() TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."set_updated_at"() TO "service_role";

GRANT EXECUTE ON FUNCTION "public"."soft_delete_calendar"(uuid) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."soft_delete_calendar"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."soft_delete_calendar"(uuid) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."soft_delete_calendar"(uuid) TO "service_role";

GRANT EXECUTE ON FUNCTION "public"."valid_time_zone_or_utc"(text) TO PUBLIC, "anon", "authenticated";

REVOKE ALL ON FUNCTION "public"."valid_time_zone_or_utc"(text) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."valid_time_zone_or_utc"(text) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."valid_time_zone_or_utc"(text) TO "service_role";

REVOKE ALL ON SCHEMA "public" FROM "supabase_auth_admin";

GRANT USAGE ON SCHEMA "public" TO "supabase_auth_admin";

REVOKE ALL ON TABLE "public"."audit_log" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."audit_log" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."audit_log" TO "service_role";

REVOKE ALL ON TABLE "public"."availability_blocks" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."availability_blocks" TO "authenticated";

REVOKE ALL ON TABLE "public"."availability_blocks" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."availability_blocks" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."availability_blocks" TO "service_role";

REVOKE ALL ON TABLE "public"."availability_rules" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."availability_rules" TO "authenticated";

REVOKE ALL ON TABLE "public"."availability_rules" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."availability_rules" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."availability_rules" TO "service_role";

REVOKE ALL ON TABLE "public"."calendars" FROM "authenticated";

GRANT INSERT, SELECT, UPDATE ON TABLE "public"."calendars" TO "authenticated";

REVOKE ALL ON TABLE "public"."calendars" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."calendars" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."calendars" TO "service_role";

REVOKE ALL ON TABLE "public"."event_attendees" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."event_attendees" TO "authenticated";

REVOKE ALL ON TABLE "public"."event_attendees" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."event_attendees" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."event_attendees" TO "service_role";

REVOKE ALL ON TABLE "public"."event_invitations" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."event_invitations" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."event_invitations" TO "service_role";

REVOKE ALL ON TABLE "public"."event_locations" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."event_locations" TO "authenticated";

REVOKE ALL ON TABLE "public"."event_locations" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."event_locations" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."event_locations" TO "service_role";

REVOKE ALL ON TABLE "public"."event_occurrence_overrides" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."event_occurrence_overrides" TO "authenticated";

REVOKE ALL ON TABLE "public"."event_occurrence_overrides" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."event_occurrence_overrides" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."event_occurrence_overrides" TO "service_role";

REVOKE ALL ON TABLE "public"."event_reminders" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."event_reminders" TO "authenticated";

REVOKE ALL ON TABLE "public"."event_reminders" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."event_reminders" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."event_reminders" TO "service_role";

REVOKE ALL ON TABLE "public"."events" FROM "authenticated";

GRANT INSERT, SELECT, UPDATE ON TABLE "public"."events" TO "authenticated";

REVOKE ALL ON TABLE "public"."events" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."events" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."events" TO "service_role";

REVOKE ALL ON TABLE "public"."notification_deliveries" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."notification_deliveries" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."notification_deliveries" TO "service_role";

REVOKE ALL ON TABLE "public"."outbox_messages" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."outbox_messages" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."outbox_messages" TO "service_role";

REVOKE ALL ON TABLE "public"."profiles" FROM "authenticated";

REVOKE ALL ("display_name") ON TABLE "public"."profiles" FROM "authenticated";

GRANT UPDATE ("display_name") ON TABLE "public"."profiles" TO "authenticated";

REVOKE ALL ("locale") ON TABLE "public"."profiles" FROM "authenticated";

GRANT UPDATE ("locale") ON TABLE "public"."profiles" TO "authenticated";

REVOKE ALL ("time_zone") ON TABLE "public"."profiles" FROM "authenticated";

GRANT UPDATE ("time_zone") ON TABLE "public"."profiles" TO "authenticated";

GRANT SELECT ON TABLE "public"."profiles" TO "authenticated";

REVOKE ALL ON TABLE "public"."profiles" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."profiles" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."profiles" TO "service_role";

ALTER TABLE "public"."availability_blocks"
  ADD CONSTRAINT "availability_blocks_time_zone_valid_check" CHECK (((time_zone IS NULL) OR public.is_valid_time_zone((time_zone)::text)));

ALTER TABLE "public"."availability_rules"
  ADD CONSTRAINT "availability_rules_time_zone_valid_check" CHECK (public.is_valid_time_zone((time_zone)::text));

ALTER TABLE "public"."calendars"
  ADD CONSTRAINT "calendars_time_zone_valid_check" CHECK (public.is_valid_time_zone((time_zone)::text));

ALTER TABLE "public"."event_occurrence_overrides"
  ADD CONSTRAINT "event_occurrence_overrides_time_zone_valid_check" CHECK (((event_time_zone IS NULL) OR public.is_valid_time_zone((event_time_zone)::text)));

ALTER TABLE "public"."events"
  ADD CONSTRAINT "events_time_zone_valid_check" CHECK (((event_time_zone IS NULL) OR public.is_valid_time_zone((event_time_zone)::text)));

ALTER TABLE "public"."profiles"
  ADD CONSTRAINT "profiles_time_zone_valid_check" CHECK (public.is_valid_time_zone((time_zone)::text));

