# Event Invitations Plan

## Goal

The creator of an event can invite people with one shareable link. Recipients don't need an account. They can accept or decline, and the creator sees who is coming. An event without a set date is **tentative**: recipients mark when they're free within a date range, and the creator picks the final time with help from the app.

## Decisions

| Topic | Decision |
| --- | --- |
| Link type | One shared link per event. Anyone with the link can respond. |
| Delivery | The app generates the link and the creator copies it and shares it however they like (text, chat, their own email). The app does not send invitations. |
| Guest identity | Guests must enter their name and email to respond. |
| Editing a response | Guests can change their response from the same browser. The app remembers them with a token stored in that browser. |
| Creator notifications | Responses appear on the event's attendee list in the app, and the creator also gets an email for each new or changed response. |
| Tentative event setup | The creator sets a date range and a duration (for example: "between Jan 5 and Jan 18, lasting 2 hours"). |
| Guest availability input | A drag-to-select grid of days × 30-minute blocks covering the date range. |
| Picking the final time | The app highlights the times when the most guests are free, and the creator confirms one. The event then becomes a normal dated event. |

## User flows

### Creator: invite people to a dated event

1. The creator opens an event they own and clicks **Get invite link**.
2. The app creates the link (or shows the existing one) with a **Copy** button.
3. The creator can **reset** the link, which makes the old one stop working, or **turn off** invitations for the event.
4. The attendee list shows each guest's name, email, response and when they responded.

### Creator: create a tentative event

1. When creating an event, the creator chooses **Date not set yet** instead of picking a date and time.
2. They enter the earliest date, the latest date, the event duration and, optionally, the hours of the day to consider (for example 9am–9pm, so the grid doesn't show the middle of the night).
3. The event is saved with status `tentative` and shows up in a **Tentative** list rather than on the calendar grid.
4. The creator gets the invite link the same way as for a dated event.

### Guest: respond to a dated event

1. The guest opens the link and sees the event's title, date and time, location and description. They never see the creator's wider calendar.
2. They enter their name and email and choose **Accept** or **Decline**.
3. The app saves the response and stores an edit token in the browser.
4. If they reopen the link in the same browser, their response is shown and they can change it.

### Guest: respond to a tentative event

1. The guest opens the link and sees the event details and a grid covering the creator's date range.
2. They drag across the grid to mark the times they're free, then enter their name and email and submit.
3. They can also choose **Can't make any of these**, which counts as declining.
4. They can come back in the same browser to change their availability.

### Creator: confirm a tentative event's time

1. The event page shows a combined grid: each block is shaded by how many guests are free, and hovering a block lists who is free.
2. The app lists the best start times for the event's duration, ranked by the number of guests free for the whole duration.
3. The creator picks a suggested time or any other time in the range, and confirms.
4. The event gets real start and end times and status `confirmed`, and appears on the calendar.
5. Each guest's response is set from their availability: accepted if they were free for the chosen time, otherwise needs action.
6. Every guest is emailed the confirmed time with the invite link, so they can still accept or decline.

## Data model changes

The current schema is described in [docs/calendar-scheduling-schema-plan.md](docs/calendar-scheduling-schema-plan.md). These changes are needed as SQL migrations.

### `events`

- Allow `status = 'tentative'` in addition to `confirmed` and `cancelled`.
- Allow the start and end columns to be null when the status is `tentative`, and require them otherwise.
- Add tentative-window columns, required only when tentative: `tentative_start_date`, `tentative_end_date`, `tentative_duration_minutes`, and optional `tentative_day_start_time` and `tentative_day_end_time`.
- Exclude tentative events from calendar range queries and conflict checks.

### `event_invite_links` (new)

| Column | Notes |
| --- | --- |
| `id` | Primary key. |
| `event_id` | Foreign key to `events`, cascade on delete. |
| `token_hash` | A hash of the random token in the URL. The raw token is never stored. |
| `created_at` | |
| `revoked_at` | Set when the creator resets the link or turns off invitations. |

At most one active link per event, enforced with a partial unique index on `event_id` where `revoked_at` is null.

### `event_attendees` (existing)

Guests who respond through the link become attendee rows with `email`, `display_name` and `response_status`. Add:

- `edit_token_hash`: the hash of the token stored in the guest's browser, used to authorize later edits.
- `source`: `link` for guests who responded through the link, `manual` for attendees the creator added by hand.

### `attendee_availability` (new)

| Column | Notes |
| --- | --- |
| `id` | Primary key. |
| `event_attendee_id` | Foreign key to `event_attendees`, cascade on delete. |
| `starts_at`, `ends_at` | One free time range. Adjacent blocks are merged before saving. |

Store absolute times (`timestamptz`) and show the grid in the viewer's time zone, with the event's time zone labelled.

## Backend

### Guest endpoints (no login)

Add to the `permitAll` rules in [SecurityConfiguration.java](backend/src/main/java/com/example/fullstacktemplate/security/SecurityConfiguration.java):

| Endpoint | Purpose |
| --- | --- |
| `GET /api/v1/invites/{token}` | Event details for the invite page, plus the tentative window if there is one. If the request carries a valid edit token, also returns the guest's current response. |
| `POST /api/v1/invites/{token}/responses` | Submit name, email, accept/decline and, for tentative events, availability ranges. Returns the edit token. |
| `PATCH /api/v1/invites/{token}/responses/me` | Update the guest's response. Requires the edit token. |

Rules for these endpoints:

- Check the token hash, that the link hasn't been revoked, and that the event isn't cancelled or in the past.
- Return a purpose-built response with only the fields the invite page needs.
- Rate-limit by IP and by link to limit spam.
- Validate that availability ranges fall inside the tentative window.

Today the backend calls Supabase with the signed-in user's token. Guests have no token, so these endpoints need server-side access: either a Supabase secret key used only by a small guest service in the backend, or Postgres functions that check the token themselves. The secret key must never reach the frontend.

### Creator endpoints (login required)

| Endpoint | Purpose |
| --- | --- |
| `POST /api/v1/events/{eventId}/invite-link` | Create the link, or return the active one. |
| `POST /api/v1/events/{eventId}/invite-link/reset` | Revoke the current link and create a new one. |
| `DELETE /api/v1/events/{eventId}/invite-link` | Turn off invitations. |
| `GET /api/v1/events/{eventId}/availability` | Combined availability and ranked suggested start times. |
| `POST /api/v1/events/{eventId}/confirm-time` | Set the final time on a tentative event, update responses and email guests. |

### Email

Needs an email provider (for example Resend or Postmark) and a verified sending domain. Emails sent:

- To the creator, when a guest responds or changes their response.
- To guests, when a tentative event's time is confirmed.
- Possibly to guests, when a confirmed event is changed or cancelled.

Send emails from a queue (the schema plan already describes a `notification_deliveries` table) so a failed send doesn't fail the guest's request. Batch the creator's emails if many responses arrive close together.

## Frontend

- **Event details:** an **Invite link** section with Copy, Reset and Turn off. The existing attendee list gains a column showing whether each person responded via the link.
- **Event editor:** a **Date not set yet** option that swaps the date and time fields for the tentative-window fields.
- **Tentative list:** tentative events need a place to appear, since they aren't on the calendar grid.
- **Invite page:** a new public route such as `/invite/[token]` that works without signing in. It shows event details, the response form and, for tentative events, the availability grid. The grid must work with touch on phones.
- **Creator availability view:** the combined grid, ranked suggestions and a Confirm button.

## Open questions

- **Same email, different browser:** if someone responds with an email that already has a response, but without that response's edit token, should the app reject it ("You've already responded"), replace the old response, or keep both and flag them to the creator? Replacing would let anyone overwrite someone else's answer if they know their email.
- **Guest limit:** should there be a maximum number of responses per link?
- **"Maybe" option:** should guests have a third choice besides Accept and Decline? Note that `response_status` already has a value called `tentative` meaning "maybe", which is easy to confuse with tentative events.
- **Changes after confirmation:** if the creator changes the time of an event after guests have accepted, should guests be emailed and their responses reset?
- **Response deadline:** should tentative events have an optional "respond by" date, after which the link stops accepting availability?

## Suggested build order

1. Database migrations for the new tables and columns, with RLS policies.
2. Invite link creation and the guest accept/decline flow for dated events.
3. Creator email notifications.
4. Tentative events: editor option, guest availability grid, creator availability view and confirmation.
5. Confirmation emails to guests.
