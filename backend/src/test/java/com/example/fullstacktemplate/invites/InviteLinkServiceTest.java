package com.example.fullstacktemplate.invites;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyMap;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.example.fullstacktemplate.api.ApiException;
import com.example.fullstacktemplate.scheduling.AuthenticatedUser;
import com.example.fullstacktemplate.scheduling.SupabaseApiClient;
import java.time.Instant;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.http.HttpStatus;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.node.NullNode;
import tools.jackson.databind.node.ObjectNode;

class InviteLinkServiceTest {

    private final ObjectMapper objectMapper = new ObjectMapper();
    private final SupabaseApiClient supabase = mock(SupabaseApiClient.class);
    private final InviteLinkService service = new InviteLinkService(supabase, objectMapper);

    // ---------------------------------------------------------------------------------------------
    // create()
    // ---------------------------------------------------------------------------------------------

    /**
     * When the events query returns no rows (the event doesn't exist, is deleted, or RLS hides it
     * because the user doesn't own it), create() throws 404 "resource_not_found" and never inserts
     * an invite link.
     */
    @Test
    void createRejectsEventTheUserDoesNotOwn() {
        UUID eventId = UUID.randomUUID();
        when(supabase.get(eq("events"), any(), anyMap())).thenReturn(objectMapper.createArrayNode()); 

        ApiException exception = assertThrows(ApiException.class, () -> service.create(user(), eventId));

        assertEquals(HttpStatus.NOT_FOUND, exception.status());
        assertEquals("resource_not_found", exception.code());
        verify(supabase, never()).insert(any(), any(), any());
    }

    /**
     * When the event's status is "cancelled", create() throws 409 "event_cancelled" and never
     * inserts an invite link.
     */
    @Test
    void createRejectsCancelledEvent() {
        UUID eventId = UUID.randomUUID();
        ObjectNode event = objectMapper.createObjectNode()
                .put("id", eventId.toString())
                .put("status", "cancelled");
        when(supabase.get(eq("events"), any(), anyMap()))
                .thenReturn(objectMapper.createArrayNode().add(event));

        ApiException exception = assertThrows(ApiException.class, () -> service.create(user(), eventId));

        assertEquals(HttpStatus.CONFLICT, exception.status());
        assertEquals("event_cancelled", exception.code());
        verify(supabase, never()).insert(any(), any(), any());
    }

    /**
     * When the insert fails with a 409 from Supabase (the unique index on active links per event),
     * create() replaces it with 409 "invite_link_exists" so the client is told to reset instead.
     */
    @Test
    void createReportsExistingActiveLinkAsConflict() {
        UUID eventId = UUID.randomUUID();
        ObjectNode event = objectMapper.createObjectNode()
                .put("id", eventId.toString())
                .put("status", "confirmed");
        when(supabase.get(eq("events"), any(), anyMap()))
                .thenReturn(objectMapper.createArrayNode().add(event));
        when(supabase.insert(eq("event_invite_links"), any(), any()))
                .thenThrow(new ApiException(HttpStatus.CONFLICT, "supabase_conflict",
                        "Supabase could not apply the change."));

        ApiException exception = assertThrows(ApiException.class, () -> service.create(user(), eventId));

        assertEquals(HttpStatus.CONFLICT, exception.status());
        assertEquals("invite_link_exists", exception.code());
    }

    /**
     * When the insert succeeds but Supabase returns an empty array, create() throws 502
     * "invalid_supabase_response" instead of returning a link without a creation time.
     */
    @Test
    void createRejectsEmptyInsertResponse() {
        UUID eventId = UUID.randomUUID();
        ObjectNode event = objectMapper.createObjectNode()
                .put("id", eventId.toString())
                .put("status", "confirmed");
        when(supabase.get(eq("events"), any(), anyMap()))
                .thenReturn(objectMapper.createArrayNode().add(event));
        when(supabase.insert(eq("event_invite_links"), any(), any()))
                .thenReturn(objectMapper.createArrayNode());

        ApiException exception = assertThrows(ApiException.class, () -> service.create(user(), eventId));

        assertEquals(HttpStatus.BAD_GATEWAY, exception.status());
        assertEquals("invalid_supabase_response", exception.code());
    }

    /**
     * On success, the row sent to Supabase holds the event id and the SHA-256 hash of the token,
     * never the raw token. The returned InviteLink carries that raw token (well-formed, 43
     * base64url characters) and the created_at timestamp from the database's response.
     */
    @Test
    void createStoresOnlyTheHashOfTheReturnedToken() {
        UUID eventId = UUID.randomUUID();
        ObjectNode event = objectMapper.createObjectNode()
                .put("id", eventId.toString())
                .put("status", "confirmed");
        when(supabase.get(eq("events"), any(), anyMap()))
                .thenReturn(objectMapper.createArrayNode().add(event));
        ObjectNode insertedRow = objectMapper.createObjectNode()
                .put("created_at", "2026-12-22T10:15:30.123456+00:00");
        when(supabase.insert(eq("event_invite_links"), any(), any()))
                .thenReturn(objectMapper.createArrayNode().add(insertedRow));

        InviteLink link = service.create(user(), eventId);

        ArgumentCaptor<JsonNode> rowCaptor = ArgumentCaptor.forClass(JsonNode.class);
        verify(supabase).insert(eq("event_invite_links"), any(), rowCaptor.capture());
        JsonNode sentRow = rowCaptor.getValue();
        assertEquals(eventId.toString(), sentRow.path("event_id").asString());
        assertEquals(InviteTokens.hash(link.token()), sentRow.path("token_hash").asString());
        assertFalse(sentRow.toString().contains(link.token()));

        assertTrue(InviteTokens.isWellFormed(link.token()));
        assertEquals(Instant.parse("2026-12-22T10:15:30.123456Z"), link.createdAt());
    }

    // ---------------------------------------------------------------------------------------------
    // reset()
    // ---------------------------------------------------------------------------------------------

    /**
     * On success, reset() calls the reset_invite_link RPC with the event id and the hash of a new
     * token, and returns that raw token with the created_at timestamp the RPC returned.
     */
    @Test
    void resetPassesOnlyTheHashOfTheReturnedTokenToTheRpc() {
        UUID eventId = UUID.randomUUID();
        ObjectNode event = objectMapper.createObjectNode()
                .put("id", eventId.toString())
                .put("status", "confirmed");
        when(supabase.get(eq("events"), any(), anyMap()))
                .thenReturn(objectMapper.createArrayNode().add(event));
        // The RPC returns a single object, not an array of rows.
        ObjectNode rpcResult = objectMapper.createObjectNode()
                .put("created_at", "2026-12-22T10:15:30.123456+00:00");
        when(supabase.rpc(eq("reset_invite_link"), any(), any())).thenReturn(rpcResult);

        InviteLink link = service.reset(user(), eventId);

        ArgumentCaptor<JsonNode> parametersCaptor = ArgumentCaptor.forClass(JsonNode.class);
        verify(supabase).rpc(eq("reset_invite_link"), any(), parametersCaptor.capture());
        JsonNode sentParameters = parametersCaptor.getValue();
        assertEquals(eventId.toString(), sentParameters.path("p_event_id").asString());
        assertEquals(InviteTokens.hash(link.token()), sentParameters.path("p_token_hash").asString());
        assertFalse(sentParameters.toString().contains(link.token()));

        assertTrue(InviteTokens.isWellFormed(link.token()));
        assertEquals(Instant.parse("2026-12-22T10:15:30.123456Z"), link.createdAt());
    }

    /**
     * When the reset_invite_link RPC returns null (the event was deleted between the ownership
     * check and the RPC), reset() throws 404 "resource_not_found".
     */
    @Test
    void resetReportsEventDeletedDuringResetAsNotFound() {
        UUID eventId = UUID.randomUUID();
        ObjectNode event = objectMapper.createObjectNode()
                .put("id", eventId.toString())
                .put("status", "confirmed");
        when(supabase.get(eq("events"), any(), anyMap()))
                .thenReturn(objectMapper.createArrayNode().add(event));
        // A SQL null comes back as the JSON body "null", which the client parses to a NullNode.
        when(supabase.rpc(eq("reset_invite_link"), any(), any())).thenReturn(NullNode.getInstance());

        ApiException exception = assertThrows(ApiException.class, () -> service.reset(user(), eventId));

        assertEquals(HttpStatus.NOT_FOUND, exception.status());
        assertEquals("resource_not_found", exception.code());
        // The ownership check throws the same 404, so make sure this one came after the RPC.
        verify(supabase).rpc(eq("reset_invite_link"), any(), any());
    }

    /**
     * When the RPC result has no string created_at field, reset() throws 502
     * "invalid_supabase_response" instead of failing while parsing the timestamp.
     */
    @Test
    void resetRejectsResponseWithoutCreatedAt() {
        UUID eventId = UUID.randomUUID();
        ObjectNode event = objectMapper.createObjectNode()
                .put("id", eventId.toString())
                .put("status", "confirmed");
        when(supabase.get(eq("events"), any(), anyMap()))
                .thenReturn(objectMapper.createArrayNode().add(event));
        when(supabase.rpc(eq("reset_invite_link"), any(), any())).thenReturn(objectMapper.createObjectNode());

        ApiException exception = assertThrows(ApiException.class, () -> service.reset(user(), eventId));

        assertEquals(HttpStatus.BAD_GATEWAY, exception.status());
        assertEquals("invalid_supabase_response", exception.code());
    }

    private AuthenticatedUser user() {
        return new AuthenticatedUser(UUID.randomUUID(), "access-token");
    }
}
