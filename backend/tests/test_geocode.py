"""Address suggestions: labels, caching and a login requirement.

The upstream service is stubbed — the test is about what this proxy makes of
the answer, not about Photon being reachable.
"""

import requests

from conftest import auth, register_admin
from routers import geocode_router

PHOTON_ANSWER = {
    "features": [
        {
            "geometry": {"type": "Point", "coordinates": [8.5402, 47.3782]},
            "properties": {
                "name": "Hauptbahnhof", "street": "Bahnhofplatz", "housenumber": "15",
                "postcode": "8001", "city": "Zürich", "country": "Schweiz",
            },
        },
        {
            "geometry": {"type": "Point", "coordinates": [8.5301, 47.3701]},
            "properties": {
                "street": "Bahnhofstrasse", "housenumber": "12",
                "postcode": "8001", "city": "Zürich", "country": "Schweiz",
            },
        },
        # Same address twice upstream must collapse to one suggestion.
        {
            "geometry": {"type": "Point", "coordinates": [8.5301, 47.3701]},
            "properties": {
                "street": "Bahnhofstrasse", "housenumber": "12",
                "postcode": "8001", "city": "Zürich", "country": "Schweiz",
            },
        },
    ]
}


class _Resp:
    def __init__(self, payload):
        self._payload = payload

    def raise_for_status(self):
        pass

    def json(self):
        return self._payload


def _stub(monkeypatch, payload=PHOTON_ANSWER):
    calls = []

    def fake_get(url, **kwargs):
        calls.append(kwargs.get("params"))
        return _Resp(payload)

    monkeypatch.setattr(geocode_router.http_requests, "get", fake_get)
    geocode_router.reset_cache()
    return calls


def test_labels_keep_name_and_street_and_drop_duplicates(client, monkeypatch):
    _stub(monkeypatch)
    h = auth(register_admin(client))
    r = client.get("/api/geocode", params={"q": "bahnhof", "lang": "de"}, headers=h)
    assert r.status_code == 200, r.text
    results = r.json()["results"]
    assert [x["label"] for x in results] == [
        "Hauptbahnhof, Bahnhofplatz 15, 8001 Zürich, Schweiz",
        "Bahnhofstrasse 12, 8001 Zürich, Schweiz",
    ]
    assert results[0]["lat"] == 47.3782 and results[0]["lon"] == 8.5402


def test_repeat_query_is_served_from_the_cache(client, monkeypatch):
    calls = _stub(monkeypatch)
    h = auth(register_admin(client))
    for _ in range(3):
        client.get("/api/geocode", params={"q": "Bahnhof", "lang": "de"}, headers=h)
    # Case differs from the first call on purpose: the key is case-insensitive.
    client.get("/api/geocode", params={"q": "BAHNHOF", "lang": "de"}, headers=h)
    assert len(calls) == 1


def test_a_short_query_asks_nobody(client, monkeypatch):
    calls = _stub(monkeypatch)
    h = auth(register_admin(client))
    assert client.get("/api/geocode", params={"q": "ab"}, headers=h).status_code == 422
    assert calls == []


def test_login_required(client, monkeypatch):
    _stub(monkeypatch)
    register_admin(client)
    assert client.get("/api/geocode", params={"q": "bahnhof"}).status_code in (401, 403)


def test_upstream_failure_says_why(client, monkeypatch):
    h = auth(register_admin(client))

    def boom(url, **kwargs):
        raise requests.ConnectTimeout("no route")

    monkeypatch.setattr(geocode_router.http_requests, "get", boom)
    geocode_router.reset_cache()
    r = client.get("/api/geocode", params={"q": "bahnhof"}, headers=h)
    assert r.status_code == 502
    assert "no route" in r.json()["detail"]


def test_disabled_tells_the_clients_so(client, monkeypatch):
    _stub(monkeypatch)
    monkeypatch.setattr(geocode_router, "ENABLED", False)
    h = auth(register_admin(client))
    r = client.get("/api/geocode", params={"q": "bahnhof"}, headers=h)
    assert r.json() == {"enabled": False, "results": []}
