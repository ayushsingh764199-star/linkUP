"""9. Discovery: places to go, from OpenStreetMap (free, no key), plus deals the owner adds.

The server asks OpenStreetMap, not the phone: answers are cached for a day so we stay
polite to their free service, and users' IP addresses aren't sent to it.
"""
import math
import time

import httpx
from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..database import get_db
from ..models import Deal, User
from ..ratelimit import _Window
from ..security import current_user

router = APIRouter(prefix="/discover", tags=["discover"])
UA = {"User-Agent": "LinkUp/0.3 (github.com/ayushsingh764199-star/linkUP)"}
GEOCODE = "https://nominatim.openstreetmap.org/search"
OVERPASS = ["https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter"]
KINDS = {
    "cafe": '["amenity"~"^(cafe|ice_cream)$"]',
    "food": '["amenity"~"^(restaurant|fast_food|food_court)$"]',
    "movies": '["amenity"="cinema"]',
    "outdoors": '["leisure"~"^(park|garden|nature_reserve|beach_resort)$"]',
    "play": '["leisure"~"^(bowling_alley|amusement_arcade|sports_centre|escape_game|water_park|ice_rink|miniature_golf)$"]',
    "sights": '["tourism"~"^(attraction|museum|viewpoint|zoo|theme_park|gallery)$"]',
}
DAY = 86400
_cache: dict[tuple, tuple[float, object]] = {}
_calls = _Window(60)


def _cached(key, fetch):
    hit = _cache.get(key)
    if hit and hit[0] > time.time():
        return hit[1]
    value = fetch()
    if len(_cache) > 2000:
        _cache.clear()
    _cache[key] = (time.time() + DAY, value)
    return value


def _get(method: str, address: str, **kw):
    r = httpx.request(method, address, headers=UA, timeout=20, **kw)
    r.raise_for_status()
    return r.json()


def geocode(area: str) -> dict:
    rows = _get("GET", GEOCODE, params={"q": area, "format": "json", "limit": 1})
    if not rows:
        raise HTTPException(404, f"Can't find “{area}” on the map. Try a bigger area or city.")
    return {"lat": float(rows[0]["lat"]), "lon": float(rows[0]["lon"]), "name": rows[0]["display_name"].split(",")[0]}


def km(lat1, lon1, lat2, lon2) -> float:
    a, b = math.radians(lat1), math.radians(lat2)
    h = (math.sin((b - a) / 2) ** 2
         + math.cos(a) * math.cos(b) * math.sin(math.radians(lon2 - lon1) / 2) ** 2)
    return 12742 * math.asin(math.sqrt(h))


def nearby(lat: float, lon: float, kind: str) -> list[dict]:
    around = f"(around:4000,{lat},{lon})"
    query = f'[out:json][timeout:15];nwr{KINDS[kind]}["name"]{around};out center 80;'
    data = None
    for server in OVERPASS:
        try:
            data = _get("POST", server, data={"data": query})
            break
        except (httpx.HTTPError, ValueError):
            continue
    if data is None:
        raise HTTPException(503, "The map service is busy. Try again in a minute.")
    out = []
    for e in data.get("elements", []):
        t = e.get("tags", {})
        at = e.get("center") or e
        if "lat" not in at:
            continue
        website = t.get("website") or t.get("contact:website") or ""
        out.append({
            "name": t["name"][:120], "lat": at["lat"], "lon": at["lon"],
            "distance_km": round(km(lat, lon, at["lat"], at["lon"]), 1),
            "address": ", ".join(x for x in (t.get("addr:street"), t.get("addr:suburb"), t.get("addr:city")) if x),
            "cuisine": t.get("cuisine", "").replace("_", " ").replace(";", ", "),
            "hours": t.get("opening_hours", ""), "phone": t.get("phone") or t.get("contact:phone") or "",
            "website": website if website.startswith(("http://", "https://")) else "",
        })
    out.sort(key=lambda p: p["distance_km"])
    return out[:40]


@router.get("/places")
def places(kind: str = "cafe", area: str = Query(default="", max_length=100),
           lat: float | None = Query(default=None, ge=-90, le=90), lon: float | None = Query(default=None, ge=-180, le=180),
           me: User = Depends(current_user)):
    """Search by area name ("Bandra, Mumbai") or by position."""
    if kind not in KINDS:
        raise HTTPException(422, f"kind must be one of: {', '.join(KINDS)}")
    if _calls.add(f"u{me.id}") > 20:
        raise HTTPException(429, "Slow down a little and try again in a minute")
    try:
        if lat is not None and lon is not None:
            # Rounded to ~1 km: better caching, and we never pass on someone's exact position.
            spot = {"lat": round(lat, 2), "lon": round(lon, 2), "name": "Near you"}
        elif area.strip():
            name = " ".join(area.lower().split())
            spot = _cached(("geo", name), lambda: geocode(name))
        else:
            raise HTTPException(422, "Type an area or share your location")
        found = _cached(("near", spot["lat"], spot["lon"], kind), lambda: nearby(spot["lat"], spot["lon"], kind))
    except (httpx.HTTPError, ValueError, KeyError):
        raise HTTPException(503, "The map service is busy. Try again in a minute.")
    return {"area": spot, "places": found, "credit": "© OpenStreetMap contributors"}


def deal_json(d: Deal) -> dict:
    return {"id": d.id, "title": d.title, "place": d.place, "details": d.details, "link": d.link, "active": d.active}


@router.get("/deals")
def deals(me: User = Depends(current_user), db: Session = Depends(get_db)):
    return [deal_json(d) for d in db.scalars(select(Deal).where(Deal.active.is_(True)).order_by(Deal.id.desc()).limit(30))]
