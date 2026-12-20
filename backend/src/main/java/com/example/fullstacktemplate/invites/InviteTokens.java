package com.example.fullstacktemplate.invites;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.HexFormat;
import java.util.regex.Pattern;

/** Creates and hashes the random tokens used by invite links and guest edit tokens. */
public final class InviteTokens {

    private static final int TOKEN_BYTES = 32;

    /** Base64url without padding: 32 bytes always encode to 43 characters. */
    private static final Pattern TOKEN_PATTERN = Pattern.compile("[A-Za-z0-9_-]{43}");

    private static final SecureRandom RANDOM = new SecureRandom();

    private InviteTokens() {
    }

    /** A new random, URL-safe token. Used for both invite links and edit tokens. */
    public static String newToken() {
        byte[] bytes = new byte[TOKEN_BYTES];
        RANDOM.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    /** The value stored in the database for a token: hex SHA-256 of the token. */
    public static String hash(String token) {
        byte[] bytes = token.getBytes(StandardCharsets.UTF_8);
        MessageDigest digest;
        try {
            digest = MessageDigest.getInstance("SHA-256");
        } catch (NoSuchAlgorithmException e) {
            // Every JVM must support SHA-256, so this cannot happen in practice.
            throw new IllegalStateException("SHA-256 not available", e);
        }
        byte[] hashedBytes = digest.digest(bytes);
        return HexFormat.of().formatHex(hashedBytes);
    }

    /** True if the token has the shape newToken() produces. Check this before hashing untrusted input. */
    public static boolean isWellFormed(String token) {
        return token != null && TOKEN_PATTERN.matcher(token).matches();
    }
}
