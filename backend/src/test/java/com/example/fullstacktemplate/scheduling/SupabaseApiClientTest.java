package com.example.fullstacktemplate.scheduling;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doReturn;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.example.fullstacktemplate.api.ApiException;
import com.example.fullstacktemplate.config.SupabaseProperties;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.mockito.ArgumentCaptor;
import org.springframework.http.HttpStatus;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.node.ObjectNode;

class SupabaseApiClientTest {

    private final ObjectMapper objectMapper = new ObjectMapper();

    private final SupabaseApiClient client = new SupabaseApiClient(
            new SupabaseProperties("", ""), objectMapper);

    // A configured client whose HTTP calls go to a mock, so tests can inspect requests and choose responses.
    private final HttpClient httpClient = mock(HttpClient.class);
    private final SupabaseApiClient configuredClient = new SupabaseApiClient(
            new SupabaseProperties("https://project-ref.supabase.co", "publishable-key"), objectMapper, httpClient);

    @Test
    void bearerSchemeIsCaseInsensitive() {
        ApiException exception = assertThrows(ApiException.class,
                () -> client.authenticate("bearer session-token"));

        assertEquals("supabase_not_configured", exception.code());
    }

    @Test
    void malformedSchemeIsRejectedBeforeContactingSupabase() {
        ApiException exception = assertThrows(ApiException.class,
                () -> client.authenticate("Basic credentials"));

        assertEquals("missing_access_token", exception.code());
    }

    @Test
    void projectUrlMustNotContainTheRestEndpointPath() {
        SupabaseApiClient misconfiguredClient = new SupabaseApiClient(
                new SupabaseProperties("https://project-ref.supabase.co/rest/v1", "publishable-key"),
                objectMapper);

        ApiException exception = assertThrows(ApiException.class,
                () -> misconfiguredClient.authenticate("Bearer session-token"));

        assertEquals("invalid_supabase_configuration", exception.code());
    }

    // ---------------------------------------------------------------------------------------------
    // anonymousRpc()
    // ---------------------------------------------------------------------------------------------

    /** Without an Authorization header, PostgREST runs the function as anon. */
    @Test
    void anonymousRpcSendsThePublishableKeyAndNoAuthorizationHeader() throws Exception {
        respondWith(200, "{\"title\":\"Team dinner\"}");
        ObjectNode parameters = objectMapper.createObjectNode().put("p_link_hash", "link-hash");

        JsonNode result = configuredClient.anonymousRpc("invite_get", parameters);

        HttpRequest request = sentRequest();
        assertEquals("POST", request.method());
        assertEquals("https://project-ref.supabase.co/rest/v1/rpc/invite_get", request.uri().toString());
        assertEquals(Optional.of("publishable-key"), request.headers().firstValue("apikey"));
        assertTrue(request.headers().firstValue("Authorization").isEmpty());
        assertEquals("Team dinner", result.path("title").asString());
    }

    @Test
    void rpcStillSendsTheUsersToken() throws Exception {
        respondWith(200, "null");
        AuthenticatedUser user = new AuthenticatedUser(UUID.randomUUID(), "session-token");

        configuredClient.rpc("reset_invite_link", user, objectMapper.createObjectNode());

        assertEquals(Optional.of("Bearer session-token"), sentRequest().headers().firstValue("Authorization"));
    }

    // ---------------------------------------------------------------------------------------------
    // Errors raised by database functions
    // ---------------------------------------------------------------------------------------------

    /** Each error the invite guest functions raise keeps its status, and its message becomes the code. */
    @ParameterizedTest
    @CsvSource({
            "404, invalid_invite_link",
            "410, event_cancelled",
            "410, event_ended",
            "400, invalid_name",
            "400, invalid_email",
            "400, invalid_response",
            "400, invalid_edit_token",
            "409, already_responded",
            "409, invite_full",
            "404, not_found",
    })
    void functionErrorsKeepTheirStatusAndBecomeTheCode(int status, String message) throws Exception {
        respondWith(status, postgrestError("PT" + status, message));

        ApiException exception = assertThrows(ApiException.class,
                () -> configuredClient.anonymousRpc("invite_respond", objectMapper.createObjectNode()));

        assertEquals(status, exception.status().value());
        assertEquals(message, exception.code());
        // A sentence for people, not the code repeated.
        assertNotEquals(message, exception.getMessage());
    }

    /** An unexpected PTxxx error is a server problem, so it isn't passed on to the caller. */
    @Test
    void unknownFunctionErrorIsTreatedAsAServerFault() throws Exception {
        respondWith(404, postgrestError("PT404", "something_else"));

        ApiException exception = assertThrows(ApiException.class,
                () -> configuredClient.anonymousRpc("invite_get", objectMapper.createObjectNode()));

        assertEquals(HttpStatus.BAD_GATEWAY, exception.status());
        assertEquals("supabase_request_failed", exception.code());
    }

    /** Only errors raised with a PTxxx errcode count, not any error whose message happens to match. */
    @Test
    void knownMessageWithoutAPtErrcodeIsNotTrusted() throws Exception {
        respondWith(400, postgrestError("P0001", "invalid_name"));

        ApiException exception = assertThrows(ApiException.class,
                () -> configuredClient.anonymousRpc("invite_respond", objectMapper.createObjectNode()));

        assertEquals("supabase_rejected_request", exception.code());
    }

    /**
     * PostgREST answers 401 when anon may not run a function. There was no user token, so that is the server's
     * fault, not an invalid token.
     */
    @Test
    void anonymousPermissionErrorIsTreatedAsAServerFault() throws Exception {
        respondWith(401, postgrestError("42501", "permission denied for function invite_get"));

        ApiException exception = assertThrows(ApiException.class,
                () -> configuredClient.anonymousRpc("invite_get", objectMapper.createObjectNode()));

        assertEquals(HttpStatus.BAD_GATEWAY, exception.status());
        assertEquals("supabase_request_failed", exception.code());
    }

    @Test
    void unauthorizedWithAUserTokenStillMeansTheTokenIsInvalid() throws Exception {
        respondWith(401, postgrestError("PGRST301", "JWT expired"));
        AuthenticatedUser user = new AuthenticatedUser(UUID.randomUUID(), "expired-token");

        ApiException exception = assertThrows(ApiException.class,
                () -> configuredClient.rpc("reset_invite_link", user, objectMapper.createObjectNode()));

        assertEquals(HttpStatus.UNAUTHORIZED, exception.status());
        assertEquals("invalid_access_token", exception.code());
    }

    // ---------------------------------------------------------------------------------------------
    // Helpers
    // ---------------------------------------------------------------------------------------------

    private void respondWith(int status, String body) throws Exception {
        @SuppressWarnings("unchecked")
        HttpResponse<String> response = mock(HttpResponse.class);
        when(response.statusCode()).thenReturn(status);
        when(response.body()).thenReturn(body);
        doReturn(response).when(httpClient).send(any(HttpRequest.class), any());
    }

    private HttpRequest sentRequest() throws Exception {
        ArgumentCaptor<HttpRequest> request = ArgumentCaptor.forClass(HttpRequest.class);
        verify(httpClient).send(request.capture(), any());
        return request.getValue();
    }

    /** An error body in the shape PostgREST sends. */
    private static String postgrestError(String code, String message) {
        return "{\"code\":\"" + code + "\",\"details\":null,\"hint\":null,\"message\":\"" + message + "\"}";
    }
}
