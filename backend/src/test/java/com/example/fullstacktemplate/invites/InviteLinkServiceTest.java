package com.example.fullstacktemplate.invites;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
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
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;

import tools.jackson.databind.ObjectMapper;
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
        // TODO
    }

    /**
     * When the insert succeeds but Supabase returns an empty array, create() throws 502
     * "invalid_supabase_response" instead of returning a link without a creation time.
     */
    @Test
    void createRejectsEmptyInsertResponse() {
        // TODO
    }

    /**
     * On success, the row sent to Supabase holds the event id and the SHA-256 hash of the token,
     * never the raw token. The returned InviteLink carries that raw token (well-formed, 43
     * base64url characters) and the created_at timestamp from the database's response.
     */
    @Test
    void createStoresOnlyTheHashOfTheReturnedToken() {
        // TODO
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
        // TODO
    }

    /**
     * When the reset_invite_link RPC returns null (the event was deleted between the ownership
     * check and the RPC), reset() throws 404 "resource_not_found".
     */
    @Test
    void resetReportsEventDeletedDuringResetAsNotFound() {
        // TODO
    }

    /**
     * When the RPC result has no string created_at field, reset() throws 502
     * "invalid_supabase_response" instead of failing while parsing the timestamp.
     */
    @Test
    void resetRejectsResponseWithoutCreatedAt() {
        // TODO
    }

    private AuthenticatedUser user() {
        return new AuthenticatedUser(UUID.randomUUID(), "access-token");
    }
}
