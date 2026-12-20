package com.example.fullstacktemplate.invites;

import java.time.Instant;

/** A newly created invite link. The raw token is returned only here, because the database keeps its hash. */
public record InviteLink(String token, Instant createdAt) {
}
