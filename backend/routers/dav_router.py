"""Minimal two-way CalDAV server for local calendars.

Two ways to reach a published local calendar:

1. Secret token URL (no login) — ``/dav/{token}/``, only for published calendars.
2. Username + password (HTTP Basic Auth) with principal discovery —
   ``/caldav/`` advertises the user's calendar-home-set and lists every
   calendar of their own as ``/caldav/{id}/``. This is what account-based clients
   (Apple Calendar, DAVx5, Thunderbird) use when you enter server + credentials.

Supported methods: OPTIONS, PROPFIND, REPORT (calendar-query / calendar-multiget),
GET, PUT, DELETE. Change detection is ctag-based (CS:getctag on the collection +
getetag per event), avoiding deletion tombstones.

Reuses ``ical_io.build_ics`` / ``parse_ics``. Note: VALARM/reminders are not
round-tripped (parse_ics ignores them).
"""

from __future__ import annotations

import base64
import uuid
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from urllib.parse import quote, unquote
from xml.sax.saxutils import escape as xml_escape

from fastapi import APIRouter, Depends, Request
from fastapi.responses import RedirectResponse, Response
from sqlalchemy import func, or_
from sqlalchemy.orm import Session

import attachments_store
import dav_util
import ical_io
import models
from auth import verify_password
from database import get_db

router = APIRouter()

# XML namespaces used across WebDAV / CalDAV.
NS_DAV = "DAV:"
NS_CAL = "urn:ietf:params:xml:ns:caldav"
NS_CS = "http://calendarserver.org/ns/"
NS_ICAL = "http://apple.com/ns/ical/"

_NS_DECL = (
    'xmlns:D="DAV:" '
    'xmlns:C="urn:ietf:params:xml:ns:caldav" '
    'xmlns:CS="http://calendarserver.org/ns/" '
    'xmlns:ICAL="http://apple.com/ns/ical/"'
)

_ALLOW = "OPTIONS, GET, HEAD, PUT, DELETE, PROPFIND, REPORT"
_MULTISTATUS_CT = "application/xml; charset=utf-8"
_LOGIN_HREF = "/caldav/"


# ── Helpers ───────────────────────────────────────────────

def _resolve(token: str, db: Session) -> models.LocalCalendar | None:
    if not token:
        return None
    return (
        db.query(models.LocalCalendar)
        .filter(
            models.LocalCalendar.dav_token == token,
            models.LocalCalendar.caldav_published == True,  # noqa: E712
        )
        .first()
    )


def _basic_auth_user(request: Request, db: Session) -> models.User | None:
    """Validate an HTTP Basic Authorization header against a Calendarr account.

    Accepts an app-specific password (always) or the account password (only when
    MFA is off — otherwise the account password would bypass 2FA, which CalDAV
    clients can't satisfy).
    """
    hdr = request.headers.get("Authorization", "")
    if not hdr.lower().startswith("basic "):
        return None
    try:
        raw = base64.b64decode(hdr.split(" ", 1)[1]).decode("utf-8")
    except Exception:
        return None
    username, sep, password = raw.partition(":")
    if not sep:
        return None
    # Login names are stored lowercase; match case-insensitively like the web login.
    user = (
        db.query(models.User)
        .filter(func.lower(models.User.username) == username.lower())
        .first()
    )
    if not user:
        return None

    # 1) App-specific passwords — always allowed, MFA-safe.
    for ap in db.query(models.AppPassword).filter(models.AppPassword.user_id == user.id).all():
        try:
            if verify_password(password, ap.password_hash):
                ap.last_used_at = datetime.now(timezone.utc).isoformat()
                db.commit()
                return user
        except Exception:
            continue

    # 2) Account password — only when 2FA is disabled.
    if not user.totp_enabled:
        try:
            if verify_password(password, user.password_hash):
                return user
        except Exception:
            return None
    return None


def _unauthorized() -> Response:
    return Response(status_code=401, headers={"WWW-Authenticate": 'Basic realm="Calendarr CalDAV"'})


def _account_calendars(user: models.User, db: Session):
    """The calendars a signed-in client sees: all of the user's own, except those
    hidden for good. Publishing only matters for the URL that needs no login; a
    published calendar stays listed even when hidden."""
    return db.query(models.LocalCalendar).filter(
        models.LocalCalendar.user_id == user.id,
        or_(models.LocalCalendar.sidebar_hidden.isnot(True),
            models.LocalCalendar.caldav_published.is_(True)),
    )


def _events(cal: models.LocalCalendar, db: Session) -> list[models.LocalEvent]:
    return (
        db.query(models.LocalEvent)
        .filter(models.LocalEvent.calendar_id == cal.id)
        .all()
    )


def _etag(ev: models.LocalEvent) -> str:
    return ev.etag or "0"


def _resource_name(ev: models.LocalEvent) -> str:
    return f"{quote(ev.uid, safe='')}.ics"


def _event_href(base: str, ev: models.LocalEvent) -> str:
    return f"{base}{_resource_name(ev)}"


def _build_ics(cal: models.LocalCalendar, evs: list[models.LocalEvent], db: Session,
               base_url: str | None = None) -> str:
    # Without a base URL (or with public links switched off) no ATTACH is
    # emitted: a relative attachment URL is useless to an external client.
    atts = None
    if base_url and attachments_store.PUBLIC_LINKS_ENABLED:
        atts = attachments_store.by_event(db, [e.id for e in evs])
    # No ORGANIZER: it carries a placeholder address, so Apple Calendar takes
    # the event for somebody else's invitation instead of the user's own.
    return ical_io.build_ics(cal, evs, organizer=False,
                             attachments_by_event=atts, base_url=base_url)


# ── XML builders ──────────────────────────────────────────

def _collection_propstat(cal: models.LocalCalendar, base: str, *,
                         principal_href: str | None = None,
                         home_href: str | None = None) -> str:
    principal_href = principal_href or base
    home_href = home_href or base
    return f"""  <D:response>
    <D:href>{base}</D:href>
    <D:propstat>
      <D:prop>
        <D:resourcetype><D:collection/><C:calendar/></D:resourcetype>
        <D:displayname>{xml_escape(cal.name or "")}</D:displayname>
        <CS:getctag>{xml_escape(cal.dav_ctag or "0")}</CS:getctag>
        <D:supported-report-set>
          <D:supported-report><D:report><C:calendar-query/></D:report></D:supported-report>
          <D:supported-report><D:report><C:calendar-multiget/></D:report></D:supported-report>
        </D:supported-report-set>
        <C:supported-calendar-component-set><C:comp name="VEVENT"/></C:supported-calendar-component-set>
        <D:current-user-privilege-set>
          <D:privilege><D:read/></D:privilege>
          <D:privilege><D:write/></D:privilege>
          <D:privilege><D:write-content/></D:privilege>
          <D:privilege><D:bind/></D:privilege>
          <D:privilege><D:unbind/></D:privilege>
        </D:current-user-privilege-set>
        <ICAL:calendar-color>{xml_escape(cal.color or "#34a853")}</ICAL:calendar-color>
        <D:current-user-principal><D:href>{principal_href}</D:href></D:current-user-principal>
        <D:principal-URL><D:href>{principal_href}</D:href></D:principal-URL>
        <C:calendar-home-set><D:href>{home_href}</D:href></C:calendar-home-set>
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>"""


def _principal_propstat(user: models.User) -> str:
    href = _LOGIN_HREF
    name = user.display_name or user.username
    return f"""  <D:response>
    <D:href>{href}</D:href>
    <D:propstat>
      <D:prop>
        <D:resourcetype><D:collection/><D:principal/></D:resourcetype>
        <D:displayname>{xml_escape(name)}</D:displayname>
        <D:current-user-principal><D:href>{href}</D:href></D:current-user-principal>
        <D:principal-URL><D:href>{href}</D:href></D:principal-URL>
        <C:calendar-home-set><D:href>{href}</D:href></C:calendar-home-set>
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>"""


def _event_propstat(base: str, ev: models.LocalEvent, *, with_data: bool = False,
                    ics: str | None = None) -> str:
    href = _event_href(base, ev)
    data = ""
    if with_data and ics is not None:
        data = f"\n        <C:calendar-data>{xml_escape(ics)}</C:calendar-data>"
    return f"""  <D:response>
    <D:href>{href}</D:href>
    <D:propstat>
      <D:prop>
        <D:resourcetype/>
        <D:getetag>"{xml_escape(_etag(ev))}"</D:getetag>
        <D:getcontenttype>text/calendar; charset=utf-8; component=VEVENT</D:getcontenttype>{data}
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>"""


def _multistatus(body: str) -> Response:
    xml = f'<?xml version="1.0" encoding="utf-8"?>\n<D:multistatus {_NS_DECL}>\n{body}\n</D:multistatus>'
    return Response(content=xml, status_code=207, media_type=_MULTISTATUS_CT)


# ── Method handlers (shared by token and Basic-Auth paths) ──

def _handle_options() -> Response:
    return Response(status_code=200, headers={
        "DAV": "1, 2, 3, calendar-access",
        "Allow": _ALLOW,
    })


def _find_event(cal: models.LocalCalendar, resource: str, db: Session) -> models.LocalEvent | None:
    name = resource.rsplit("/", 1)[-1]
    if name.endswith(".ics"):
        name = name[:-4]
    uid = unquote(name)
    return (
        db.query(models.LocalEvent)
        .filter(
            models.LocalEvent.calendar_id == cal.id,
            models.LocalEvent.uid == uid,
        )
        .first()
    )


def _handle_propfind(cal: models.LocalCalendar, base: str, resource: str, depth: str,
                     db: Session, *, principal_href: str | None = None,
                     home_href: str | None = None) -> Response:
    # PROPFIND on a single event resource.
    if resource:
        ev = _find_event(cal, resource, db)
        if not ev:
            return Response(status_code=404)
        return _multistatus(_event_propstat(base, ev))

    # Collection: always include collection props; Depth:1 adds each event.
    parts = [_collection_propstat(cal, base, principal_href=principal_href, home_href=home_href)]
    if depth != "0":
        for ev in _events(cal, db):
            parts.append(_event_propstat(base, ev))
    return _multistatus("\n".join(parts))


def _handle_report(cal: models.LocalCalendar, base: str, body: bytes, db: Session,
                   base_url: str | None = None) -> Response:
    report_type = None
    hrefs: list[str] = []
    if body:
        try:
            root = ET.fromstring(body)
            report_type = root.tag.split("}")[-1]  # calendar-query | calendar-multiget
            hrefs = [el.text for el in root.iter(f"{{{NS_DAV}}}href") if el.text]
        except ET.ParseError:
            pass

    if report_type == "calendar-multiget" and hrefs:
        wanted = {unquote(h.rstrip("/").rsplit("/", 1)[-1]) for h in hrefs}
        evs = [ev for ev in _events(cal, db) if f"{ev.uid}.ics" in wanted]
    else:
        # calendar-query (or unknown) → return the whole calendar.
        evs = _events(cal, db)

    parts = []
    for ev in evs:
        ics = _build_ics(cal, [ev], db, base_url)
        parts.append(_event_propstat(base, ev, with_data=True, ics=ics))
    return _multistatus("\n".join(parts) if parts else "")


def _handle_get(cal: models.LocalCalendar, resource: str, db: Session,
                *, head: bool = False, base_url: str | None = None) -> Response:
    ev = _find_event(cal, resource, db)
    if not ev:
        return Response(status_code=404)
    ics = _build_ics(cal, [ev], db, base_url)
    headers = {"ETag": f'"{_etag(ev)}"'}
    return Response(
        content=b"" if head else ics,
        media_type="text/calendar; charset=utf-8",
        headers=headers,
    )


def _handle_put(cal: models.LocalCalendar, resource: str, body: bytes, db: Session) -> Response:
    try:
        parsed = ical_io.parse_ics(body)
    except ValueError:
        return Response(status_code=400)
    items = parsed.get("events") or []
    if not items:
        return Response(status_code=400)
    # A series with a changed occurrence arrives as several VEVENTs in any
    # order; storing the occurrence would replace the whole series with it.
    item = next((i for i in items if not i.get("recurrence_id")), items[0])

    # Key by the VEVENT UID; fall back to the resource name.
    uid = item.get("uid")
    if not uid:
        name = resource.rsplit("/", 1)[-1]
        uid = unquote(name[:-4] if name.endswith(".ics") else name) or str(uuid.uuid4())

    # Scope to THIS calendar — never touch another calendar's/user's event that
    # happens to share the UID (local_events.uid is globally unique).
    ev = (
        db.query(models.LocalEvent)
        .filter(
            models.LocalEvent.calendar_id == cal.id,
            models.LocalEvent.uid == uid,
        )
        .first()
    )
    created = ev is None
    if created:
        # If the UID already exists elsewhere, the global UNIQUE constraint would
        # 500 on commit — reject cleanly with 409 instead.
        if db.query(models.LocalEvent.id).filter(models.LocalEvent.uid == uid).first():
            return Response(status_code=409)
        ev = models.LocalEvent(calendar_id=cal.id, uid=uid, creator_id=cal.user_id)
        db.add(ev)
    ev.title = item.get("title") or "(ohne Titel)"
    ev.start = item["start"]
    ev.end = item["end"]
    ev.all_day = item.get("all_day", False)
    ev.location = item.get("location")
    ev.description = item.get("description")
    ev.rrule = item.get("rrule")
    ev.exdate = item.get("exdate")
    # Only LocalEvent columns are written here, so attachments in the side table
    # survive an external client rewriting the event. Do NOT start parsing the
    # ICS ATTACH property: an inline ENCODING=BASE64 attachment would be
    # unbounded in size and its content never sniffed.
    dav_util.bump_dav(cal, ev)
    db.commit()
    db.refresh(ev)
    return Response(status_code=201 if created else 204, headers={"ETag": f'"{_etag(ev)}"'})


def _handle_delete(cal: models.LocalCalendar, resource: str, db: Session) -> Response:
    ev = _find_event(cal, resource, db)
    if not ev:
        return Response(status_code=404)
    dav_util.bump_dav(cal)
    stale = attachments_store.purge_for_events(db, [ev.id])
    db.delete(ev)
    db.commit()
    attachments_store.unlink_all(stale)
    return Response(status_code=204)


async def _dispatch_collection(request: Request, cal: models.LocalCalendar, base: str,
                               resource: str, db: Session, *,
                               principal_href: str | None = None,
                               home_href: str | None = None) -> Response:
    """Serve a single calendar collection; auth/ownership already checked."""
    method = request.method.upper()
    if method == "PROPFIND":
        depth = request.headers.get("Depth", "0")
        return _handle_propfind(cal, base, resource, depth, db,
                                principal_href=principal_href, home_href=home_href)
    # The public origin as clients actually reach us, for ATTACH URLs.
    base_url = dav_util.public_base(request)
    if method == "REPORT":
        return _handle_report(cal, base, await request.body(), db, base_url)
    if method in ("GET", "HEAD"):
        if not resource:
            ics = _build_ics(cal, _events(cal, db), db, base_url)
            return Response(content=ics, media_type="text/calendar; charset=utf-8")
        return _handle_get(cal, resource, db, head=(method == "HEAD"), base_url=base_url)
    if method == "PUT":
        return _handle_put(cal, resource, await request.body(), db)
    if method == "DELETE":
        if not resource:
            return Response(status_code=403)  # don't delete the collection itself
        return _handle_delete(cal, resource, db)
    return Response(status_code=405, headers={"Allow": _ALLOW})


# ── Token path (no login): /dav/{token}/… ─────────────────

async def _dispatch_token(request: Request, token: str, resource: str, db: Session) -> Response:
    if request.method.upper() == "OPTIONS":
        return _handle_options()
    cal = _resolve(token, db)
    if not cal:
        return Response(status_code=404)
    base = f"/dav/{token}/"
    return await _dispatch_collection(request, cal, base, resource, db)


_METHODS = ["OPTIONS", "GET", "HEAD", "PUT", "DELETE", "PROPFIND", "REPORT"]


@router.api_route("/dav/{token}", methods=_METHODS, include_in_schema=False)
async def dav_collection(token: str, request: Request, db: Session = Depends(get_db)):
    return await _dispatch_token(request, token, "", db)


@router.api_route("/dav/{token}/{resource:path}", methods=_METHODS, include_in_schema=False)
async def dav_resource(token: str, resource: str, request: Request, db: Session = Depends(get_db)):
    return await _dispatch_token(request, token, resource, db)


# ── Basic-Auth path (username/password): /caldav/… ────────

async def _dispatch_home(request: Request, db: Session) -> Response:
    """Principal + calendar-home-set: lists the user's calendars."""
    if request.method.upper() == "OPTIONS":
        return _handle_options()
    user = _basic_auth_user(request, db)
    if not user:
        return _unauthorized()
    if request.method.upper() != "PROPFIND":
        return Response(status_code=405, headers={"Allow": _ALLOW})
    depth = request.headers.get("Depth", "0")
    parts = [_principal_propstat(user)]
    if depth != "0":
        for cal in _account_calendars(user, db).all():
            parts.append(_collection_propstat(
                cal, f"/caldav/{cal.id}/",
                principal_href=_LOGIN_HREF, home_href=_LOGIN_HREF))
    return _multistatus("\n".join(parts))


async def _dispatch_auth_calendar(request: Request, cal_id: int, resource: str, db: Session) -> Response:
    if request.method.upper() == "OPTIONS":
        return _handle_options()
    user = _basic_auth_user(request, db)
    if not user:
        return _unauthorized()
    cal = _account_calendars(user, db).filter(models.LocalCalendar.id == cal_id).first()
    if not cal:
        return Response(status_code=404)
    base = f"/caldav/{cal.id}/"
    return await _dispatch_collection(request, cal, base, resource, db,
                                      principal_href=_LOGIN_HREF, home_href=_LOGIN_HREF)


@router.api_route("/.well-known/caldav", methods=["OPTIONS", "GET", "PROPFIND"], include_in_schema=False)
async def wellknown_caldav(request: Request):
    if request.method.upper() == "OPTIONS":
        return _handle_options()
    # Point discovery at the principal/home collection.
    return RedirectResponse(url=_LOGIN_HREF, status_code=301)


@router.api_route("/caldav", methods=_METHODS, include_in_schema=False)
@router.api_route("/caldav/", methods=_METHODS, include_in_schema=False)
async def caldav_home(request: Request, db: Session = Depends(get_db)):
    return await _dispatch_home(request, db)


@router.api_route("/caldav/{cal_id:int}", methods=_METHODS, include_in_schema=False)
async def caldav_calendar(cal_id: int, request: Request, db: Session = Depends(get_db)):
    return await _dispatch_auth_calendar(request, cal_id, "", db)


@router.api_route("/caldav/{cal_id:int}/{resource:path}", methods=_METHODS, include_in_schema=False)
async def caldav_calendar_resource(cal_id: int, resource: str, request: Request, db: Session = Depends(get_db)):
    return await _dispatch_auth_calendar(request, cal_id, resource, db)
