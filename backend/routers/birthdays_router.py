"""Birthday sync device tracking.

The iOS app reports, after each Contacts birthday sync, which device it was and
how many birthdays it manages. The web shows this as a "birthdays come from
these devices" list. Birthday events themselves are ordinary local events
(see local_router); this router only tracks the sync sources.
"""

from datetime import date, datetime, timedelta, timezone
from typing import Literal, Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy.orm import Session

import dav_util
import models
import permissions
from auth import get_current_user
from database import get_db

router = APIRouter()


class SyncReport(BaseModel):
    device_id: str
    device_name: str
    count: int = 0


@router.post("/sync-report")
def report_sync(
    data: SyncReport,
    db: Session = Depends(get_db),
    current_user: models.User = Depends(get_current_user),
):
    """Upsert the (user, device) sync record after a Contacts birthday sync."""
    row = (
        db.query(models.BirthdaySyncDevice)
        .filter(
            models.BirthdaySyncDevice.user_id == current_user.id,
            models.BirthdaySyncDevice.device_id == data.device_id,
        )
        .first()
    )
    now = datetime.now(timezone.utc).isoformat()
    name = (data.device_name or "Gerät")[:120]
    if row is None:
        db.add(models.BirthdaySyncDevice(
            user_id=current_user.id, device_id=data.device_id,
            device_name=name, last_sync=now, count=data.count,
        ))
    else:
        row.device_name = name
        row.last_sync = now
        row.count = data.count
    db.commit()
    return {"ok": True}


@router.get("/devices")
def list_devices(
    db: Session = Depends(get_db),
    current_user: models.User = Depends(get_current_user),
):
    rows = (
        db.query(models.BirthdaySyncDevice)
        .filter(models.BirthdaySyncDevice.user_id == current_user.id)
        .order_by(models.BirthdaySyncDevice.last_sync.desc())
        .all()
    )
    return [
        {
            "device_id": r.device_id,
            "device_name": r.device_name,
            "last_sync": r.last_sync,
            "count": r.count,
        }
        for r in rows
    ]


# ── Contact birthdays: remove / memorial / change date ────────────────────
#
# A contact birthday comes back on every sync, so it cannot simply be deleted
# here. The user's choice is stored on the row; the device the birthday came
# from (contact:<deviceId>:<contactId>) carries it out on its next sync and
# reports back with "applied" or "failed". Hidden rows stay in the table so the
# sync recognises them and does not create them again.

class BirthdayAction(BaseModel):
    action: Literal["remove", "memorial", "set_date", "undo", "restore", "applied", "failed"]
    reason: Optional[Literal["deceased", "no_contact", "wrong_date"]] = None
    # Overrides the calendar's "delete in contact" switch for this one birthday:
    # the hidden list offers the deletion after the fact, when the switch was
    # off at the time. None = follow the switch.
    in_contact: Optional[bool] = None
    month: Optional[int] = None
    day: Optional[int] = None
    year: Optional[int] = None  # None = year unknown


def _contact_birthday(db: Session, user: models.User, uid: str):
    ev = db.query(models.LocalEvent).filter(models.LocalEvent.uid == uid).first()
    if not ev:
        raise HTTPException(404, "Event not found")
    cal = permissions.accessible_local_calendar(db, user, ev.calendar_id, require_write=True)
    if not cal.is_birthday or not (ev.external_uid or "").startswith("contact:"):
        raise HTTPException(422, "Not a contact birthday")
    return ev, cal


def _set_date(ev: models.LocalEvent, month: int, day: int, year: Optional[int]):
    try:
        start = date(year or 1970, month, day)
    except (TypeError, ValueError):
        raise HTTPException(422, "Invalid date")
    # Keep whatever time/zone suffix the row already uses; only the date changes.
    ev.start = start.isoformat() + (ev.start or "")[10:]
    ev.end = (start + timedelta(days=1)).isoformat() + (ev.end or "")[10:]
    ev.birth_year = year


@router.post("/{uid}/action")
def birthday_action(
    uid: str,
    data: BirthdayAction,
    db: Session = Depends(get_db),
    current_user: models.User = Depends(get_current_user),
):
    ev, cal = _contact_birthday(db, current_user, uid)
    a = data.action
    if a == "remove":
        in_contact = (cal.birthday_delete_in_contact if data.in_contact is None
                      else data.in_contact)
        ev.birthday_state = "remove" if in_contact else "hidden"
        ev.birthday_reason = data.reason
    elif a == "memorial":
        ev.birthday_state, ev.birthday_reason = "memorial", "deceased"
    elif a == "set_date":
        _set_date(ev, data.month, data.day, data.year)
        if ev.birthday_state is None:
            ev.birthday_state = "set_date"
    elif a in ("undo", "restore"):
        ev.birthday_state = ev.birthday_reason = None
    elif a == "applied":  # the source device changed the contact
        if ev.birthday_state == "remove":
            dav_util.bump_dav(cal, None)
            db.delete(ev)
            db.commit()
            return {"ok": True, "deleted": True}
        if ev.birthday_state == "set_date":
            ev.birthday_state = None
    elif a == "failed":  # the contact could not be changed (e.g. read-only account)
        if ev.birthday_state == "remove":
            ev.birthday_state, ev.birthday_reason = "hidden", "contact_readonly"
        elif ev.birthday_state == "set_date":
            ev.birthday_state = None
    dav_util.bump_dav(cal, ev)
    db.commit()
    return {"ok": True, "birthday_state": ev.birthday_state}


@router.get("/hidden")
def list_hidden(
    db: Session = Depends(get_db),
    current_user: models.User = Depends(get_current_user),
):
    """Hidden contact birthdays of the user's birthday calendar, for the restore list."""
    rows = (
        db.query(models.LocalEvent)
        .join(models.LocalCalendar, models.LocalCalendar.id == models.LocalEvent.calendar_id)
        .filter(
            models.LocalCalendar.user_id == current_user.id,
            models.LocalCalendar.is_birthday == True,  # noqa: E712
            models.LocalEvent.birthday_state == "hidden",
        )
        .order_by(models.LocalEvent.title)
        .all()
    )
    return [
        {"uid": r.uid, "title": r.title, "start": (r.start or "")[:10],
         "birth_year": r.birth_year, "reason": r.birthday_reason}
        for r in rows
    ]
