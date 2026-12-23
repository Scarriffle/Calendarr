# Calendarr API

How to connect another application to a Calendarr instance.

Calendarr is self-hosted, so there is no central API host. Replace
`https://cal.example.com` with the address of the instance you connect to, and
use HTTPS: every method below sends a secret in the request.

## 1. Pick an interface

| You want to | Use | Credential |
|---|---|---|
| **Read** events: dashboard, briefing, home automation | [Agenda API](#2-agenda-api-read-only) | API key |
| **Sync** a calendar both ways with a calendar client or library | [CalDAV](#3-caldav-two-way-sync) | App password or secret URL |
| **Create or edit** events, manage calendars, build a full client | [REST API](#4-rest-api-full-access) | Login session token |

Take the first one that covers your case. The Agenda API is the only one with a
response format designed as an external contract. The REST API is what
Calendarr's own web, iOS and Android clients use. It has no version number and
can change with any release.

API keys are read-only and work on the Agenda API only. To write without
storing the user's login, use CalDAV with an app password.

## 2. Agenda API (read-only)

1. In the web UI, open **Settings → Profile → API keys** and create a key. It
   is shown once.
2. Request a day:

```bash
curl -H "Authorization: Bearer $CALENDARR_KEY" \
  "https://cal.example.com/api/agenda?tz=Europe/Berlin"
```

```json
{
  "date": "2026-11-26",
  "timezone": "Europe/Berlin",
  "start": "2026-11-26T00:00:00+01:00",
  "end": "2026-11-27T00:00:00+01:00",
  "days": 1,
  "count": 1,
  "errors": [],
  "events": [
    {
      "title": "Zahnarzt",
      "start": "2026-11-26T08:30:00+00:00",
      "end": "2026-11-26T09:15:00+00:00",
      "all_day": false,
      "location": "Praxis Dr. Meier",
      "calendar": "Persönlich",
      "color": "#34a853",
      "source": "local"
    }
  ]
}
```

Parameters, fields and status codes: [AGENDA_API.md](AGENDA_API.md). Read its
[known limitations](AGENDA_API.md#known-limitations) too.

## 3. CalDAV (two-way sync)

Works with Apple Calendar, Thunderbird, DAVx5 and CalDAV libraries. Signing in
gives access to the **local** calendars the user owns and has ticked under
**Settings → Calendars** (on by default). The secret URL is switched on
separately, per calendar. Calendars shared with the user and calendars from
Google, iCal, Home Assistant or another CalDAV server are not available here.

| Access | URL | Authentication |
|---|---|---|
| Account, lists the ticked calendars | `https://cal.example.com/caldav/` | HTTP Basic: username + app password |
| One calendar | `https://cal.example.com/dav/{token}/` | None. The URL is the secret and grants **read and write** |

`/.well-known/caldav` redirects to `/caldav/`. App passwords are created under
**Settings → Profile**. The account password also works, but only while
two-factor authentication is off.

```bash
# List the calendars
curl -u "alice:$APP_PASSWORD" -X PROPFIND -H "Depth: 1" \
  https://cal.example.com/caldav/

# Download one calendar as iCalendar
curl -u "alice:$APP_PASSWORD" https://cal.example.com/caldav/3/

# Create or replace an event
curl -u "alice:$APP_PASSWORD" -X PUT -H "Content-Type: text/calendar" \
  --data-binary @event.ics https://cal.example.com/caldav/3/my-event-uid.ics

# Delete it
curl -u "alice:$APP_PASSWORD" -X DELETE \
  https://cal.example.com/caldav/3/my-event-uid.ics
```

What to know when you write a client:

- **Methods:** `OPTIONS`, `GET`, `HEAD`, `PUT`, `DELETE`, `PROPFIND`, `REPORT`
  (`calendar-query`, `calendar-multiget`). There is no `sync-collection`.
- **Detecting changes:** compare the collection's `getctag`, then each event's
  `getetag`.
- **`calendar-query` filters are ignored.** You always get the whole calendar,
  so filter by time on your side.
- **`If-Match` is not checked.** The last write wins.
- **Name the resource after the event's `UID`** (`{UID}.ics`). The server
  stores events by `UID`, not by the URL you `PUT` to.
- **One event per `PUT`.** Changed single occurrences of a series
  (`RECURRENCE-ID`) are dropped.
- **Reminders (`VALARM`) are not transferred** in either direction.
- `PUT` returns `201` (created), `204` (updated), `400` (unreadable) or `409`
  (the UID already exists in another calendar).

## 4. REST API (full access)

A session token can do everything its user can do in the web UI, including
changing settings and deleting calendars. For an unattended integration, use a
separate Calendarr user and share only the calendars it needs.

### 4.1 Log in

```bash
curl -X POST https://cal.example.com/api/auth/login \
  -H "Content-Type: application/json" \
  -d '{"username": "alice", "password": "...", "remember_me": true}'
```

```json
{
  "access_token": "eyJhbGciOi...",
  "token_type": "bearer",
  "user": { "id": 1, "username": "alice", "display_name": "Alice", "is_admin": false }
}
```

Send the token with every other request: `Authorization: Bearer <access_token>`.

- A token lasts 7 days, or 180 days with `remember_me: true`. There is no
  refresh endpoint, so log in again after a `401`.
- With two-factor authentication on, the answer is `401` with
  `"detail": "2fa_required"`. Repeat the request with the current code in
  `totp_code`.
- 10 failed attempts lock the account for 15 minutes (`429`).
- Tokens can be revoked before they expire, for example when the user signs
  out everywhere.
- Accounts that only sign in through SSO have no password to use here.

### 4.2 Conventions

- **Times** are ISO 8601, with `Z` or an offset (`2026-11-26T08:30:00Z`). A
  time without an offset is read as UTC. In query strings, encode `+` as `%2B`.
- **All-day events** use `YYYY-MM-DD`, and `end` is **exclusive**: a one-day
  event on the 26th ends on the 27th.
- **Local events are stored as sent.** The server does not check that
  `start` and `end` are valid dates.
- **Colours** are `#rrggbb`.
- **Partial updates:** in a `PUT`, fields you leave out stay unchanged unless
  noted otherwise.
- **Trailing slashes matter.** `/api/groups/` works, `/api/groups` does not.
  Use the paths exactly as written.
- **No CORS headers are sent.** Call the API from a server or a native app, not
  from a web page on another domain.
- **Errors** look like `{"detail": "..."}`. For a request that fails
  validation (`422`), `detail` can be a list. Messages are partly German and
  can change, so decide by status code. `2fa_required` is the exception.

| Code | Meaning |
|---|---|
| `400` | Invalid input, or an external source could not be reached |
| `401` | Token missing, expired or revoked |
| `403` | Visible to you, but not allowed |
| `404` | Does not exist, or you may not see it |
| `409`, `413` | Limit reached or conflict; file too large |
| `422` | Request failed validation |
| `429` | Too many failed logins |
| `500` | Also returned when an external calendar rejects a change |

### 4.3 Read events

| Method | Path | Notes |
|---|---|---|
| `GET` | `/api/caldav/events?start=...&end=...` | **All** sources merged, despite the path |
| `GET` | `/api/caldav/events/search?q=...` | Title, location and description. 2–120 characters, from 1 year back to 2 years ahead, at most 200 hits. `truncated` tells you if there were more |

```bash
curl -H "Authorization: Bearer $TOKEN" \
  "https://cal.example.com/api/caldav/events?start=2026-11-01T00:00:00Z&end=2026-12-01T00:00:00Z"
```

```json
{
  "events": [
    {
      "id": "0b0f6c1e-6f0e-4d0e-9a53-2f1f3a4f9f11",
      "url": "local://0b0f6c1e-6f0e-4d0e-9a53-2f1f3a4f9f11",
      "title": "Zahnarzt",
      "start": "2026-11-26T08:30:00Z",
      "end": "2026-11-26T09:15:00Z",
      "allDay": false,
      "location": "Praxis Dr. Meier",
      "description": "",
      "color": null,
      "rrule": null,
      "exdate": null,
      "calendar_id": "local-3",
      "calendar_name": "Persönlich",
      "calendarColor": "#34a853",
      "source": "local",
      "type": "local",
      "creator": { "id": 1, "display_name": "Alice" },
      "private": false,
      "reminders": [15],
      "attachment_count": 0
    }
  ],
  "errors": []
}
```

Calendars with `sidebar_hidden` (hidden permanently) are always left out.
`enabled` is only the checkbox in the web UI: add `enabled_only=true` to leave
out unticked calendars too, as the web UI and the Agenda API do. The search
accepts the same parameter.

All sources provide `id`, `url`, `title`, `start`, `end`, `allDay`, `location`,
`description`, `color`, `calendar_id`, `calendar_name`, `calendarColor` and
`source`. Treat everything else as optional. Some events also carry
`display_title` (prefer it for display) or `read_only`.

Recurring local events are returned as separate occurrences that share one
`id`. Identify an occurrence by `id` plus `start`. The
[known limitations](AGENDA_API.md#known-limitations) of the Agenda API apply
here too, because both read the same data.

### 4.4 Create, change and delete events

Which endpoint to use depends on the event's `source`. `calendar_id` in an
event has a prefix, but the write endpoints expect the bare number: `local-3`
becomes `3`.

| `source` | `calendar_id` | Create | Change (`PUT`) / delete (`DELETE`) |
|---|---|---|---|
| `local` | `local-3` | `POST /api/local/events` | `/api/local/events/{id}` |
| `caldav` | `7` | `POST /api/caldav/events` | `/api/caldav/events/{id}?event_url={url}&calendar_id=7` |
| `google` | `google-5` | `POST /api/google/events` | `/api/google/events/5/{id}` |
| `homeassistant` | `homeassistant-1` | `POST /api/homeassistant/events` | `/api/homeassistant/events/1/{id}` |
| `ical` | `ical-2` | not possible | `/api/ical/events/2/{id}` |

URL-encode `id` and `event_url`.

```bash
curl -X POST https://cal.example.com/api/local/events \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "calendar_id": 3,
    "title": "Zahnarzt",
    "start": "2026-11-26T08:30:00Z",
    "end": "2026-11-26T09:15:00Z",
    "location": "Praxis Dr. Meier",
    "reminders": [15]
  }'
```

The response is the complete event. Its `id` is what you need to change or
delete it.

| Field | Type | Available for | Notes |
|---|---|---|---|
| `calendar_id` | int | create | Required. For Google it is called `calendar_db_id` |
| `title`, `start`, `end` | string | all | Required on create |
| `allDay` | bool | all | Default `false` |
| `location`, `description` | string | all | |
| `color` | string | local, caldav, ical (change only) | |
| `rrule` | string | local, caldav | `FREQ=WEEKLY;BYDAY=MO`, without `RRULE:`. Write `UNTIL` in UTC (`20261231T235959Z`). `""` removes it on change |
| `exdate` | string | local, caldav (change only) | Adds **one** skipped occurrence, `YYYYMMDD` |
| `private` | bool | local | Hides the details from other users |
| `reminders` | int[] | local | Minutes before the start. `[]` removes them on change |
| `external_uid` | string | local | Your own stable ID, see below |

Per source:

- **Local:** set `external_uid` when you import from another system. A second
  `POST` with the same `external_uid` in the same calendar updates the event
  instead of duplicating it, so retries are safe.
- **Local and CalDAV:** changing or deleting a recurring event affects the
  **whole series**. To drop one occurrence, `PUT` its date as `exdate`.
- **CalDAV:** create returns only `{"uid", "calendar_id"}`. Read the event
  again to get the `url` you need for changes.
- **Google and Home Assistant:** partial updates do not work here. Always send
  the full event with `title`, `start`, `end` and `allDay`, plus `location` and
  `description` if set.
- **Home Assistant:** events without a `uid` in Home Assistant cannot be
  changed.
- **iCal:** the subscribed feed is never modified. Changes and deletions apply
  only inside Calendarr.

### 4.5 List and manage calendars

There is no single list of all calendars. Each source has its own:

| Method | Path | Returns |
|---|---|---|
| `GET` | `/api/local/calendars` | Own, shared and group calendars. Writable if `owned` is `true` or `permission` is `read_write` |
| `GET` | `/api/caldav/accounts` | CalDAV accounts, each with `calendars` |
| `GET` | `/api/google/accounts` | Google accounts, each with `calendars` |
| `GET` | `/api/homeassistant/accounts` | Home Assistant accounts, each with `calendars` |
| `GET` | `/api/ical/subscriptions` | iCal subscriptions |

Local calendars:

| Method | Path | Notes |
|---|---|---|
| `POST` | `/api/local/calendars` | `{"name": "Work", "color": "#4285f4"}` |
| `PUT` | `/api/local/calendars/{id}` | Owner only. For example `name`, `color`, `enabled`, `caldav_login` (listed for a CalDAV login), `caldav_published` (secret URL). While published, the response contains `caldav_url` and `caldav_login_url` |
| `DELETE` | `/api/local/calendars/{id}` | Owner only. Deletes all its events and attachments |
| `GET` | `/api/local/calendars/{id}/export` | Download as `.ics` |
| `POST` | `/api/local/calendars/{id}/import` | Multipart field `file`, `.ics` up to 5 MB. Returns `imported`, `skipped`, `errors`. Existing UIDs are skipped, not updated |
| `GET` | `/api/local/calendars/{id}/shares` | Owner only |
| `POST` | `/api/local/calendars/{id}/shares` | Owner only. `{"user_id": 2, "permission": "read"}` or `"read_write"`. User IDs come from `GET /api/users/directory` |
| `DELETE` | `/api/local/calendars/{id}/shares/{user_id}` | Owner only |

### 4.6 Attachments (local events only)

| Method | Path | Notes |
|---|---|---|
| `GET` | `/api/local/events/{id}/attachments` | List |
| `POST` | `/api/local/events/{id}/attachments` | Multipart field `file`. PDF, image or text, 10 MB each, 10 per event |
| `GET` | `/api/local/attachments/{attachment_id}` | Download |
| `DELETE` | `/api/local/attachments/{attachment_id}` | |

### 4.7 Groups

| Method | Path | Notes |
|---|---|---|
| `GET` | `/api/groups/` | Groups you belong to |
| `GET` | `/api/groups/{id}` | Members, and `group_calendar_id` for writing group events through `/api/local/events` |
| `GET` | `/api/groups/{id}/combined?start=...&end=...` | Events of the group calendar and of the calendars members share into it |

### 4.8 Everything else

Every instance serves a machine-readable OpenAPI schema without login:

```bash
curl https://cal.example.com/openapi.json
```

Import it into Postman, Insomnia or a client generator. It lists every REST
endpoint with its parameters and request body, including settings, users,
birthdays and invitations. It does not describe response bodies, and it leaves
out CalDAV. There is no built-in Swagger page.

## 5. Security

- Use one API key or app password per integration, so you can revoke one
  without breaking the others.
- Limit an API key to the calendars it needs.
- Do not put keys, tokens or `/dav/{token}/` URLs in logs or source code.
- If a `/dav/{token}/` URL leaks, replace it with
  `POST /api/local/calendars/{id}/dav-token/rotate`. The old URL stops working
  immediately.
