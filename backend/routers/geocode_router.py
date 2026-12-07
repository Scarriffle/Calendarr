"""Address suggestions for the event editor's location field.

The location field stays a free-text string — the suggestions only help filling
it in, so nothing about the event payload changes. The lookup lives here rather
than in each client so all three (web, iOS, Android) behave the same and the
upstream service can be swapped in one place.

Upstream is Photon (OpenStreetMap), which is built for type-ahead and free to
use. ``GEOCODE_URL`` points it at your own instance when the typed text should
not leave the house; ``GEOCODE_ENABLED=0`` turns the feature off, which makes
the clients hide the suggestion list.

shortcut: the public Photon instance is shared and has no rate limit we can
see — the clients debounce and this caches for ten minutes, which is enough for
a handful of users. Upgrade by self-hosting (GEOCODE_URL) if that stops holding.
"""

import os
import time

import requests as http_requests
from fastapi import APIRouter, Depends, HTTPException, Query

import models
from auth import get_current_user

router = APIRouter()

PHOTON_URL = os.environ.get("GEOCODE_URL", "https://photon.komoot.io/api").rstrip("/")
ENABLED = os.environ.get("GEOCODE_ENABLED", "1") != "0"

# Identifies the software, nothing about the instance or its users.
USER_AGENT = "Calendarr/1.0 (calendar server; address autocomplete)"

_CACHE: dict[tuple[str, str], tuple[float, list]] = {}
_CACHE_TTL = 600.0
_CACHE_MAX = 500


def reset_cache() -> None:
    """For tests and for a config change at runtime."""
    _CACHE.clear()


def _label(props: dict) -> str:
    """One readable line out of Photon's address parts, coarse to fine.

    A plain street address gives "Bahnhofstrasse 12, 8001 Zürich, Schweiz"; a
    named place keeps its name AND the street, because "Hauptbahnhof" alone is
    ambiguous in a calendar entry read weeks later.
    """
    street = " ".join(p for p in (props.get("street"), props.get("housenumber")) if p)
    name = props.get("name") or ""
    parts = []
    if name:
        parts.append(name)
    if street and street != name:
        parts.append(street)
    town = props.get("city") or props.get("town") or props.get("village") or props.get("county")
    locality = " ".join(p for p in (props.get("postcode"), town) if p)
    if locality:
        parts.append(locality)
    if props.get("country"):
        parts.append(props["country"])
    return ", ".join(parts)


@router.get("")
def geocode(
    q: str = Query(..., min_length=3, max_length=150),
    lang: str = Query("en", pattern="^[a-z]{2}$"),
    limit: int = Query(6, ge=1, le=10),
    current_user: models.User = Depends(get_current_user),
):
    """Address suggestions for `q`. Login required so the proxy is not an open relay.

    Returns `{"enabled": bool, "results": [{"label", "lat", "lon"}]}`. Clients put
    the label in the location field; the coordinates are only there so a client
    can offer a map link without asking again, and are not stored on the event.
    """
    if not ENABLED:
        return {"enabled": False, "results": []}

    query = q.strip()
    if len(query) < 3:
        return {"enabled": True, "results": []}

    key = (query.casefold(), lang)
    hit = _CACHE.get(key)
    now = time.time()
    if hit and now - hit[0] < _CACHE_TTL:
        return {"enabled": True, "results": hit[1][:limit]}

    # Photon's own languages; anything else gets the untranslated names.
    photon_lang = lang if lang in ("de", "en", "fr", "it") else "en"
    try:
        resp = http_requests.get(
            PHOTON_URL,
            params={"q": query, "lang": photon_lang, "limit": limit},
            headers={"User-Agent": USER_AGENT},
            timeout=6,
        )
        resp.raise_for_status()
        payload = resp.json()
    except http_requests.RequestException as exc:
        # Say why: a silent empty list looks like "no such address" to the user.
        raise HTTPException(502, f"Address lookup failed: {exc}") from exc
    except ValueError as exc:
        raise HTTPException(502, "Address lookup returned no usable answer") from exc

    results = []
    seen = set()
    for feature in (payload.get("features") or []):
        props = feature.get("properties") or {}
        label = _label(props)
        if not label or label in seen:
            continue
        seen.add(label)
        coords = (feature.get("geometry") or {}).get("coordinates") or []
        results.append({
            "label": label,
            "lon": coords[0] if len(coords) == 2 else None,
            "lat": coords[1] if len(coords) == 2 else None,
        })

    if len(_CACHE) >= _CACHE_MAX:
        oldest = min(_CACHE, key=lambda k: _CACHE[k][0])
        del _CACHE[oldest]
    _CACHE[key] = (now, results)
    return {"enabled": True, "results": results}
