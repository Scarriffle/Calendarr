"""CalDAV access with a login, as Apple Calendar and DAVx5 use it."""

import re
from datetime import timezone

from icalendar import Calendar

from conftest import auth, create_user, register_admin


def _calendar(client, token, name):
    r = client.post("/api/local/calendars", headers=auth(token), json={"name": name})
    assert r.status_code == 200, r.text
    return r.json()["id"]


def _event(client, token, cal_id, **extra):
    r = client.post("/api/local/events", headers=auth(token), json={
        "calendar_id": cal_id, "title": "Termin",
        "start": "2026-06-01T10:00:00+02:00", "end": "2026-06-01T11:00:00+02:00", **extra})
    assert r.status_code == 200, r.text
    return r.json()["id"]


def _names(client, *login):
    r = client.request("PROPFIND", "/caldav/", headers={"Depth": "1"}, auth=login)
    assert r.status_code == 207, r.text
    return re.findall(r"/caldav/\d+/</D:href>.*?<D:displayname>(.*?)</", r.text, re.S)


def test_login_lists_own_calendars_without_publishing(client):
    admin = register_admin(client)
    _calendar(client, admin, "Privat")
    hidden = _calendar(client, admin, "Weg")
    client.put(f"/api/local/calendars/{hidden}", headers=auth(admin), json={"sidebar_hidden": True})
    _, bob = create_user(client, admin, "bob")
    foreign = _calendar(client, bob, "Fremd")

    assert _names(client, "admin", "pw") == ["Privat"]
    assert client.get(f"/caldav/{foreign}/", auth=("admin", "pw")).status_code == 404
    assert client.get(f"/caldav/{hidden}/", auth=("admin", "pw")).status_code == 404


def test_app_password_opens_the_account(client):
    admin = register_admin(client)
    _calendar(client, admin, "Privat")
    pw = client.post("/api/profile/app-passwords", headers=auth(admin),
                     json={"label": "iPhone"}).json()["password"]
    assert re.fullmatch(r"([a-z2-9]{5}-){3}[a-z2-9]{5}", pw)
    assert _names(client, "admin", pw) == ["Privat"]
    assert client.request("PROPFIND", "/caldav/", auth=("admin", "falsch")).status_code == 401


def test_events_are_written_so_that_apple_calendar_reads_them(client):
    admin = register_admin(client)
    cal = _calendar(client, admin, "Privat")
    uid = _event(client, admin, cal, rrule="FREQ=DAILY;COUNT=3")
    r = client.put(f"/api/local/events/{uid}", headers=auth(admin), json={"exdate": "20260602"})
    assert r.status_code == 200, r.text

    ics = client.get(f"/caldav/{cal}/", auth=("admin", "pw")).text
    assert "TZID" not in ics and "ORGANIZER" not in ics
    ev = Calendar.from_ical(ics).walk("VEVENT")[0]
    assert ev["DTSTART"].dt.astimezone(timezone.utc).hour == 8
    assert "EXDATE:20260602T080000Z" in ics


def test_all_day_exception_is_a_date(client):
    admin = register_admin(client)
    cal = _calendar(client, admin, "Privat")
    uid = _event(client, admin, cal, allDay=True, start="2026-06-01", end="2026-06-02",
                 rrule="FREQ=DAILY;COUNT=3")
    client.put(f"/api/local/events/{uid}", headers=auth(admin), json={"exdate": "20260602"})
    assert "EXDATE;VALUE=DATE:20260602" in client.get(f"/caldav/{cal}/", auth=("admin", "pw")).text


def test_changed_occurrence_does_not_replace_the_series(client):
    admin = register_admin(client)
    cal = _calendar(client, admin, "Privat")
    vevent = "BEGIN:VEVENT\r\nUID:serie\r\nDTSTART:{}\r\nSUMMARY:{}\r\n{}\r\nEND:VEVENT\r\n"
    body = ("BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:x\r\n"
            + vevent.format("20260602T120000Z", "Ausnahme", "RECURRENCE-ID:20260602T080000Z")
            + vevent.format("20260601T080000Z", "Serie", "RRULE:FREQ=DAILY;COUNT=3")
            + "END:VCALENDAR\r\n")
    r = client.put(f"/caldav/{cal}/serie.ics", content=body, auth=("admin", "pw"))
    assert r.status_code == 201, r.text
    ics = client.get(f"/caldav/{cal}/", auth=("admin", "pw")).text
    assert "SUMMARY:Serie" in ics and "RRULE" in ics
