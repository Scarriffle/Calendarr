"""Contact birthdays: remove, hide, memorial and date change wait for the source
device and never come back through the sync."""

from conftest import auth, register_admin


def _setup(client, delete_in_contact):
    tok = register_admin(client)
    h = auth(tok)
    cal = client.post("/api/local/calendars", headers=h,
                      json={"name": "Geburtstage", "color": "#E0407F", "is_birthday": True}).json()
    client.put(f"/api/local/calendars/{cal['id']}", headers=h,
               json={"birthday_notify_days_before": 1, "birthday_delete_in_contact": delete_in_contact})
    ev = client.post("/api/local/events", headers=h, json={
        "calendar_id": cal["id"], "title": "Anna", "start": "1996-12-10T12:00:00",
        "end": "1996-12-11T12:00:00", "allDay": True, "rrule": "FREQ=YEARLY",
        "external_uid": "contact:dev1:abc", "birth_year": 1996,
    }).json()
    return h, cal, ev


def _act(client, h, uid, **body):
    r = client.post(f"/api/birthdays/{uid}/action", headers=h, json=body)
    assert r.status_code == 200, r.text
    return r.json()


def _row(client, h, cal):
    rows = client.get(f"/api/local/calendars/{cal['id']}/birthdays", headers=h).json()
    return rows[0] if rows else None


def test_remove_waits_for_device_then_deletes(client):
    h, cal, ev = _setup(client, True)
    assert _act(client, h, ev["id"], action="remove", reason="no_contact")["birthday_state"] == "remove"
    assert _row(client, h, cal)["birthday_state"] == "remove"
    # a resync of the same contact must not clear the pending removal
    client.post("/api/local/events", headers=h, json={
        "calendar_id": cal["id"], "title": "Anna", "start": "1996-12-10T12:00:00",
        "end": "1996-12-11T12:00:00", "allDay": True, "rrule": "FREQ=YEARLY",
        "external_uid": "contact:dev1:abc", "birth_year": 1996})
    assert _row(client, h, cal)["birthday_state"] == "remove"
    assert _act(client, h, ev["id"], action="applied")["deleted"] is True
    assert _row(client, h, cal) is None


def test_failed_removal_lands_in_hidden_list_and_restores(client):
    h, cal, ev = _setup(client, True)
    _act(client, h, ev["id"], action="remove", reason="no_contact")
    _act(client, h, ev["id"], action="failed")
    hidden = client.get("/api/birthdays/hidden", headers=h).json()
    assert [x["uid"] for x in hidden] == [ev["id"]] and hidden[0]["reason"] == "contact_readonly"
    _act(client, h, ev["id"], action="restore")
    assert client.get("/api/birthdays/hidden", headers=h).json() == []


def test_remove_without_contact_write_only_hides(client):
    h, cal, ev = _setup(client, False)
    assert _act(client, h, ev["id"], action="remove", reason="no_contact")["birthday_state"] == "hidden"


def test_memorial_drops_age_and_reminder(client):
    h, cal, ev = _setup(client, False)
    _act(client, h, ev["id"], action="memorial")
    import local_events_util, models
    from database import SessionLocal
    db = SessionLocal()
    try:
        row = db.query(models.LocalEvent).filter_by(uid=ev["id"]).one()
        d = local_events_util.build_local_event_dict(row, row.calendar, rrule=None)
    finally:
        db.close()
    assert d["birthday_state"] == "memorial"
    assert d["display_title"] == "Anna" and d["reminders"] == []


def test_set_date_keeps_time_suffix_and_waits(client):
    h, cal, ev = _setup(client, True)
    assert _act(client, h, ev["id"], action="set_date", month=2, day=29, year=1996)["birthday_state"] == "set_date"
    row = _row(client, h, cal)
    assert (row["month"], row["day"], row["birth_year"]) == (2, 29, 1996)
    assert client.post(f"/api/birthdays/{ev['id']}/action", headers=h,
                       json={"action": "set_date", "month": 2, "day": 30}).status_code == 422


def test_manual_birthday_is_refused(client):
    h, cal, _ = _setup(client, True)
    ev = client.post("/api/local/events", headers=h, json={
        "calendar_id": cal["id"], "title": "Opa", "start": "1940-05-01T12:00:00",
        "end": "1940-05-02T12:00:00", "allDay": True, "rrule": "FREQ=YEARLY"}).json()
    assert client.post(f"/api/birthdays/{ev['id']}/action", headers=h,
                       json={"action": "remove"}).status_code == 422
