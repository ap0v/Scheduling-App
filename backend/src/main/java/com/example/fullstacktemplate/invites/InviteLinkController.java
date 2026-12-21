package com.example.fullstacktemplate.invites;

import com.example.fullstacktemplate.scheduling.AuthenticatedUser;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/events/{eventId}")
public class InviteLinkController {
    private final InviteLinkService inviteService;

    public InviteLinkController(InviteLinkService inviteService) {
        this.inviteService = inviteService;
    }

    @GetMapping("/invite-link")
    public InviteLinkStatus inviteLinkStatus(@AuthenticationPrincipal AuthenticatedUser user, @PathVariable UUID eventId)
    {
        return inviteService.status(user, eventId);
    }

    @PostMapping("/invite-link")
    @ResponseStatus(HttpStatus.CREATED)
    public InviteLink createInviteLink(@AuthenticationPrincipal AuthenticatedUser user, @PathVariable UUID eventId)
    {
        return inviteService.create(user, eventId);
    }

    @PostMapping("/invite-link/reset")
    public InviteLink resetInviteLink(@AuthenticationPrincipal AuthenticatedUser user, @PathVariable UUID eventId)
    {
        return inviteService.reset(user, eventId);
    }

    @DeleteMapping("/invite-link")
    public ResponseEntity<Void> deleteInviteLink(@AuthenticationPrincipal AuthenticatedUser user, @PathVariable UUID eventId)
    {
        inviteService.disable(user, eventId);
        return ResponseEntity.noContent().build();
    }
}
