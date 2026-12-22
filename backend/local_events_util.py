"""Shared builders for local-event API dicts.

Every local event returned by the API (the local router, the unified event
merge in caldav_router, and the group combined view) must look identical and
carry the additive collaboration fields: ``creator``, ``private``, ``type``,
and — in the group view — ``owner`` and ``is_group_event``.

Centralising this avoids the three near-duplicate dict constructions that used
to live in caldav_router.py.
"""

import logging
from datetime import datetime as dt_datetime, date as dt_date, timedelta, timezone as dt_timezone
from typing import Optional

from dateutil.rrule import rrulestr
from sqlalchemy import or_
from sqlalchemy.orm import Session

import models

logger = logging.getLogger(__name__)


def resolve_creator(ev: models.LocalEvent, *, name_cache: Optional[dict] = None) -> Optional[dict]:
    """Build the ``creator`` payload for an event.

    Returns ``{"id": int, "display_name": username}`` for a local creator,
    ``{"id": None, "display_name": "<name> (importiert)"}`` for an imported
    event, or ``None`` when no creator info exists (legacy events).

    ``name_cache`` maps user_id -> username to avoid per-event DB lookups; the
    creator relationship is used as a fallback.
    """
    if ev.creator_id:
        display = None
        if name_cache is not None:
            display = name_cache.get(ev.creator_id)
        if display is None and ev.creator is not None:
            display = ev.creator.display_name or ev.creator.username
        if display is not None:
            return {"id": ev.creator_id, "display_name": display}
    if ev.creator_name_external:
        return {"id": None, "display_name": f"{ev.creator_name_external} (importiert)"}
    return None


def private_visibility_for(db: Session, user_id: int) -> str:
    """A user's chosen visibility for their private events ('hidden' | 'busy')."""
    s = db.query(models.UserSettings).filter(models.UserSettings.user_id == user_id).first()
    return (s.private_event_visibility if s else None) or "busy"


# Only these fields survive 'busy' anonymisation — a whitelist, so no content
# field (title/location/description/creator/calendar name/recurrence) can leak.
_BUSY_KEEP = {
    "id", "url", "start", "end", "allDay", "calendar_id", "calendarColor",
    "source", "type", "owner", "is_group_event", "display_color", "read_only",
}


def mask_busy_event(event: dict) -> dict:
    """Anonymise a private event for 'busy' visibility: keep only timing /
    identity / render fields, drop ALL content."""
    masked = {k: event[k] for k in _BUSY_KEEP if k in event}
    masked["title"] = "Beschäftigt"
    masked["location"] = ""
    masked["description"] = ""
    masked["calendar_name"] = ""
    masked["creator"] = None
    masked["color"] = None
    masked["rrule"] = None
    masked["exdate"] = None
    masked["private"] = True
    # "This busy block has 3 files" is a small but real leak, and _BUSY_KEEP
    # would drop the key entirely — set it so clients get a defined value.
    masked["attachment_count"] = 0
    return masked


def apply_event_privacy(
    event: dict, *, owner_id, is_private: bool, requester_id: int, visibility: str
) -> Optional[dict]:
    """Enforce another user's private-event visibility on a built event dict.

    Returns the event unchanged for the requester's own events or non-private
    events, ``None`` when the owner chose 'hidden', or a busy-masked copy when
    the owner chose 'busy'. Used by BOTH the merge read and the combined view so
    the privacy rule can never drift between them.
    """
    if not is_private or owner_id == requester_id:
        return event
    if visibility == "hidden":
        return None
    return mask_busy_event(event)


def overlaps_range(start: str, end: str, all_day: bool, range_start, range_end) -> bool:
    """Whether stored event times overlap the timezone-aware [range_start, range_end).

    All-day events have no timezone, so they are compared with the wall clock
    of the requested range. Unreadable values count as a match: showing a broken
    event is better than losing it silently.
    """
    try:
        if all_day:
            ev_start = dt_datetime.fromisoformat(start[:10])
            ev_end = dt_datetime.fromisoformat(end[:10])
            range_start = range_start.replace(tzinfo=None)
            range_end = range_end.replace(tzinfo=None)
        else:
            ev_start = dt_datetime.fromisoformat(start.replace("Z", "+00:00"))
            ev_end = dt_datetime.fromisoformat(end.replace("Z", "+00:00"))
            if ev_start.tzinfo is None:
                ev_start = ev_start.replace(tzinfo=dt_timezone.utc)
            if ev_end.tzinfo is None:
                ev_end = ev_end.replace(tzinfo=dt_timezone.utc)
    except (ValueError, TypeError, AttributeError):
        return True
    # The second half keeps zero-length events that start inside the range.
    return ev_start < range_end and (ev_end > range_start or ev_start >= range_start)


def local_events_in_range(db: Session, calendar_id: int, range_start, range_end) -> list:
    """Events of a calendar that overlap the range, plus every recurring one
    (``expand_recurring_local`` trims those).

    Times are stored as text with whatever offset the client sent, so SQL can
    only preselect: by date, padded by more than the largest UTC offset.
    """
    first = (range_start.astimezone(dt_timezone.utc) - timedelta(days=1)).date().isoformat()
    last = (range_end.astimezone(dt_timezone.utc) + timedelta(days=2)).date().isoformat()
    rows = (
        db.query(models.LocalEvent)
        .filter(
            models.LocalEvent.calendar_id == calendar_id,
            or_(
                models.LocalEvent.rrule != None,  # noqa: E711
                (models.LocalEvent.start < last) & (models.LocalEvent.end >= first),
            ),
        )
        .all()
    )
    return [
        ev for ev in rows
        if ev.rrule or overlaps_range(ev.start, ev.end, ev.all_day, range_start, range_end)
    ]


def build_local_event_dict(
    ev: models.LocalEvent,
    cal: models.LocalCalendar,
    *,
    start: Optional[str] = None,
    end: Optional[str] = None,
    all_day: Optional[bool] = None,
    rrule: Optional[str] = ...,
    creator: Optional[dict] = None,
    owner: Optional[dict] = None,
    is_group_event: bool = False,
    read_only: bool = False,
    attachment_count: int = 0,
) -> dict:
    """Build the unified dict for a single local event (or occurrence).

    ``start``/``end``/``all_day`` override the stored values (used when emitting
    an expanded recurrence occurrence). ``owner``/``is_group_event`` are only set
    by the group combined view. ``read_only`` marks events the requester may not
    edit (someone else's calendar), so clients can hide edit/delete.
    """
    d = {
        "id": ev.uid,
        "url": f"local://{ev.uid}",
        "title": ev.title,
        "start": ev.start if start is None else start,
        "end": ev.end if end is None else end,
        "allDay": ev.all_day if all_day is None else all_day,
        "location": ev.location or "",
        "description": ev.description or "",
        "color": ev.color,
        "rrule": ev.rrule if rrule is ... else rrule,
        "exdate": ev.exdate,
        "calendar_id": f"local-{cal.id}",
        "calendar_name": cal.name,
        "calendarColor": cal.color,
        "source": "local",
        "type": "local",
        "creator": creator,
        "private": bool(ev.is_private),
        "reminders": [int(x) for x in (ev.reminders or "").split(",") if x.strip().lstrip("-").isdigit()],
        # Only a COUNT, never the list: the merged read loops over every event,
        # so a lazy relationship here would be one query per event across a
        # whole month, and a recurring event would repeat the same array on
        # every occurrence. Clients fetch the list when a detail view opens.
        "attachment_count": attachment_count,
    }
    # Birthday calendars: the server owns the presentation. It flags the event so
    # clients can show a cake icon, appends the age computed for THIS occurrence
    # (so it stays correct as years pass), and — when the calendar defines a
    # "notify N days before" — injects a reminder so the mobile schedulers fire
    # it. Web has no notification delivery, so the reminder is display-only there.
    if getattr(cal, "is_birthday", False):
        d["is_birthday"] = True
        state = getattr(ev, "birthday_state", None)
        ext = ev.external_uid or ""
        if ext.startswith("contact:"):
            # contact:<deviceId>:<contactId> — clients name the device via /birthdays/devices
            d["birthday_source"] = "contact"
            d["birthday_device_id"] = ext.split(":")[1] if ext.count(":") >= 2 else None
        d["birth_year"] = ev.birth_year
        if state:
            d["birthday_state"] = state
            d["birthday_reason"] = ev.birthday_reason
        display = ev.title
        if ev.birth_year and state != "memorial":
            try:
                occ_year = int(str(d["start"])[:4])
                age = occ_year - int(ev.birth_year)
                if age >= 0:
                    display = f"{ev.title} ({age})"
            except (ValueError, TypeError):
                pass
        d["display_title"] = display
        # Honour the calendar's mute: injecting a reminder here would hand the
        # schedulers something to fire for a calendar the user silenced.
        if (not d["reminders"] and state not in ("memorial", "remove")
                and cal.birthday_notify_days_before is not None
                and getattr(cal, "reminders_enabled", True)):
            d["reminders"] = [int(cal.birthday_notify_days_before) * 1440]
    if owner is not None:
        d["owner"] = owner
    if is_group_event:
        d["is_group_event"] = True
    if read_only:
        d["read_only"] = True
    return d


def expand_recurring_local(
    ev: models.LocalEvent,
    local_cal: models.LocalCalendar,
    range_start,
    range_end,
    *,
    creator: Optional[dict] = None,
    owner: Optional[dict] = None,
    is_group_event: bool = False,
    read_only: bool = False,
    attachment_count: int = 0,
) -> list:
    """Expand a recurring LocalEvent into the occurrences that overlap the
    timezone-aware range."""
    results = []
    excluded = set()
    if ev.exdate:
        for d in ev.exdate.split(","):
            d = d.strip()
            if d:
                excluded.add(d)
    try:
        ev_start_str = ev.start.replace("Z", "+00:00")
        ev_end_str = ev.end.replace("Z", "+00:00")

        if ev.all_day:
            ev_start = dt_date.fromisoformat(ev_start_str[:10])
            ev_end = dt_date.fromisoformat(ev_end_str[:10])
            duration = ev_end - ev_start
            rule = rrulestr(f"RRULE:{ev.rrule}", dtstart=dt_datetime.combine(ev_start, dt_datetime.min.time()))
            occurrences = rule.between(
                range_start.replace(tzinfo=None) - max(duration, timedelta(0)),
                range_end.replace(tzinfo=None), inc=True)
            for occ in occurrences:
                occ_start = occ.date()
                occ_key = occ_start.strftime("%Y%m%d")
                if occ_key in excluded:
                    continue
                occ_end = occ_start + duration
                if not overlaps_range(occ_start.isoformat(), occ_end.isoformat(), True,
                                      range_start, range_end):
                    continue
                results.append(build_local_event_dict(
                    ev, local_cal,
                    start=occ_start.isoformat(), end=occ_end.isoformat(), all_day=True,
                    creator=creator, owner=owner, is_group_event=is_group_event,
                    read_only=read_only, attachment_count=attachment_count,
                ))
        else:
            ev_start = dt_datetime.fromisoformat(ev_start_str)
            ev_end = dt_datetime.fromisoformat(ev_end_str)
            if ev_start.tzinfo is None:
                ev_start = ev_start.replace(tzinfo=dt_timezone.utc)
            if ev_end.tzinfo is None:
                ev_end = ev_end.replace(tzinfo=dt_timezone.utc)
            duration = ev_end - ev_start
            rule = rrulestr(f"RRULE:{ev.rrule}", dtstart=ev_start)
            occurrences = rule.between(
                range_start - max(duration, timedelta(0)), range_end, inc=True)
            for occ in occurrences:
                occ_key = occ.strftime("%Y%m%d")
                if occ_key in excluded:
                    continue
                occ_end = occ + duration
                if not overlaps_range(occ.isoformat(), occ_end.isoformat(), False,
                                      range_start, range_end):
                    continue
                results.append(build_local_event_dict(
                    ev, local_cal,
                    start=occ.isoformat(), end=occ_end.isoformat(), all_day=False,
                    creator=creator, owner=owner, is_group_event=is_group_event,
                    read_only=read_only, attachment_count=attachment_count,
                ))
    except Exception as exc:
        logger.warning("Error expanding recurring event %s: %s", ev.uid, exc)
        # Fall back to a single event, where it belongs.
        if overlaps_range(ev.start, ev.end, ev.all_day, range_start, range_end):
            results.append(build_local_event_dict(
                ev, local_cal, creator=creator, owner=owner, is_group_event=is_group_event,
                read_only=read_only, attachment_count=attachment_count,
            ))
    return results
