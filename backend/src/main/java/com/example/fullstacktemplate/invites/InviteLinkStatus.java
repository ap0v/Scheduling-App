package com.example.fullstacktemplate.invites;

import java.time.Instant;

/** Whether an event's invitations are on. {@code createdAt} is null when there is no active link. */
public record InviteLinkStatus(boolean active, Instant createdAt) {
}
