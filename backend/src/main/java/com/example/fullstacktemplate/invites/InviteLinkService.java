package com.example.fullstacktemplate.invites;

import java.time.Instant;
import java.time.OffsetDateTime;
import java.util.Map;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

import com.example.fullstacktemplate.api.ApiException;
import com.example.fullstacktemplate.scheduling.AuthenticatedUser;
import com.example.fullstacktemplate.scheduling.SupabaseApiClient;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.node.ObjectNode;

@Service
public class InviteLinkService {

    private static final String TABLE_EVENTS = "events";
    private static final String TABLE_EVENT_INVITE_LINKS = "event_invite_links";
    private static final String RPC_RESET_INVITE_LINK = "reset_invite_link";
    private static final String FIELD_CREATED_AT = "created_at";
    private static final String FIELD_EVENT_ID = "event_id";
    private static final String FIELD_REVOKED_AT = "revoked_at";
    private static final String FILTER_IS_NULL = "is.null";

    private final SupabaseApiClient supabase;
    private final ObjectMapper objectMapper;

    public InviteLinkService(SupabaseApiClient supabase, ObjectMapper objectMapper) {
        this.supabase = supabase;
        this.objectMapper = objectMapper;
    }

    /** Whether the event has an active invite link, and when it was created. Never returns a token. */
    public InviteLinkStatus status(AuthenticatedUser user, UUID eventId) {
        ObjectNode link = activeLink(user, eventId);
        if(link == null) {
            return new InviteLinkStatus(false,null);
        }
        Instant createdAt = OffsetDateTime.parse(link.path(FIELD_CREATED_AT).asString()).toInstant();
        return new InviteLinkStatus(true, createdAt);
    }

    /**
     * Turns invitations on by creating the event's link, and returns its token.
     *
     * @throws ApiException 404 if the user doesn't own the event, 409 if it is cancelled or already has an
     *         active link
     */
    public InviteLink create(AuthenticatedUser user, UUID eventId) {
        requireOwnedEvent(user, eventId);

        String token = InviteTokens.newToken();
        ObjectNode row = objectMapper.createObjectNode();
        row.put(FIELD_EVENT_ID, eventId.toString());
        row.put("token_hash", InviteTokens.hash(token));

        JsonNode inserted;
        try {
            inserted = supabase.insert(TABLE_EVENT_INVITE_LINKS, user, row);
        } catch (ApiException exception) {
            if (exception.status() == HttpStatus.CONFLICT) {
                throw new ApiException(HttpStatus.CONFLICT, "invite_link_exists",
                        "This event already has an invite link. Reset it to get a new one.");
            }
            throw exception;
        }

        ObjectNode link = firstRow(inserted);
        if (link == null) {
            throw new ApiException(HttpStatus.BAD_GATEWAY, "invalid_supabase_response",
                    "Supabase did not return the new invite link.");
        }
        // Use the database's timestamp, so this matches what status() reports later.
        Instant createdAt = OffsetDateTime.parse(link.path(FIELD_CREATED_AT).asString()).toInstant();
        return new InviteLink(token, createdAt);
    }

    /**
     * Revokes the active link, if there is one, and creates a new one. The reset_invite_link database
     * function does both in one transaction, so a failure can't leave the event without a link.
     *
     * @throws ApiException 404 if the user doesn't own the event, 409 if it is cancelled
     */
    public InviteLink reset(AuthenticatedUser user, UUID eventId) {
        requireOwnedEvent(user, eventId);

        String token = InviteTokens.newToken();
        ObjectNode parameters = objectMapper.createObjectNode();
        parameters.put("p_event_id", eventId.toString());
        parameters.put("p_token_hash", InviteTokens.hash(token));

        JsonNode result = supabase.rpc(RPC_RESET_INVITE_LINK, user, parameters);
        if (result == null || result.isNull()) {
            // The function returns null when it can't see the event, so it was deleted after the check above.
            throw new ApiException(HttpStatus.NOT_FOUND, "resource_not_found",
                    "The requested event was not found.");
        }
        if (!result.path(FIELD_CREATED_AT).isString()) {
            throw new ApiException(HttpStatus.BAD_GATEWAY, "invalid_supabase_response",
                    "Supabase returned an unexpected response shape.");
        }
        Instant createdAt = OffsetDateTime.parse(result.path(FIELD_CREATED_AT).asString()).toInstant();
        return new InviteLink(token, createdAt);
    }

    /** Turns invitations off by revoking the active link. Does nothing if there is none. */
    public void disable(AuthenticatedUser user, UUID eventId) {
        ObjectNode change = objectMapper.createObjectNode();
        change.put(FIELD_REVOKED_AT, Instant.now().toString());
        supabase.updateMinimal(TABLE_EVENT_INVITE_LINKS, user, Map.of(
                FIELD_EVENT_ID, "eq." + eventId,
                FIELD_REVOKED_AT, FILTER_IS_NULL), change);
    }

    /**
     * The event, if the user owns it and it is neither deleted nor cancelled. RLS lets only the owner of the
     * event's calendar read it, so a row coming back proves ownership.
     *
     * @throws ApiException 404 if the event doesn't exist, is deleted or belongs to someone else, 409 if it
     *         is cancelled
     */
    private ObjectNode requireOwnedEvent(AuthenticatedUser user, UUID eventId) {
        ObjectNode event = firstRow(supabase.get(TABLE_EVENTS, user, Map.of(
                "select", "id,status",
                "id", "eq." + eventId,
                "deleted_at", FILTER_IS_NULL)));
        if (event == null) {
            throw new ApiException(HttpStatus.NOT_FOUND, "resource_not_found",
                    "The requested event was not found.");
        }
        if ("cancelled".equals(event.path("status").asString())) {
            throw new ApiException(HttpStatus.CONFLICT, "event_cancelled",
                    "Invitations can't be turned on for a cancelled event.");
        }
        return event;
    }

    /** The event's active (unrevoked) link row, or null if invitations are off. */
    private ObjectNode activeLink(AuthenticatedUser user, UUID eventId) {
        return firstRow(supabase.get(TABLE_EVENT_INVITE_LINKS, user, Map.of(
        "select", "id,created_at",
        FIELD_EVENT_ID, "eq." + eventId,
        FIELD_REVOKED_AT, FILTER_IS_NULL)));
    }

    /** The first row of a PostgREST response, or null if there is none. */
    private ObjectNode firstRow(JsonNode response) {
        if (!response.isArray()) {
            throw new ApiException(HttpStatus.BAD_GATEWAY, "invalid_supabase_response",
                    "Supabase returned an unexpected response shape.");
        }
        if (response.isEmpty() || !response.get(0).isObject()) {
            return null;
        }
        return (ObjectNode) response.get(0);
    }
}
