"""Sections 8–12: fun, discovery, safety, admin/business, platform."""
import hashlib
import hmac
import json
import re
import time
from datetime import date, datetime, timedelta

import pytest

from app import config, totp
from app.common import extra
from app.database import SessionLocal
from app.models import LiveLocation, Plan, PlanExtra, UserExtra, utcnow
from app.routers import discover, fun, notifications
from tests.conftest import png


def squad_of(owner, *others, name="Goa Gang"):
    s = owner.post("/squads", json={"name": name, "emoji": "🔥"}).json()
    for o in others:
        assert o.post("/squads/join", json={"code": s["invite_code"]}).status_code == 200
    return s


def plan_at(squad_id, owner, when, going=(), **extra_row):
    """A plan put straight in the database, so it can be in the past."""
    with SessionLocal() as db:
        from app.models import Rsvp
        p = Plan(squad_id=squad_id, title="Hangout", starts_at=when, created_by=owner.id, created_at=when)
        p.rsvps = [Rsvp(user_id=g.id, status="in") for g in (owner, *going)]
        db.add(p)
        db.flush()
        if extra_row:
            db.add(PlanExtra(plan_id=p.id, **extra_row))
        db.commit()
        return p.id


def make_admin(person):
    with SessionLocal() as db:
        extra(db, person.id).is_admin = True
        db.commit()


# ───────── 8. Fun ─────────
def test_streak_rules():
    today = date(2026, 12, 24)  # a Thursday
    weeks = [today - timedelta(weeks=n) for n in (0, 1, 2)]
    assert fun.streak(weeks, today) == (3, 3)
    assert fun.streak(weeks[1:], today) == (2, 2)  # this week isn't over yet: still alive
    assert fun.streak(weeks[2:], today) == (0, 1)  # a whole week was missed
    assert fun.streak([], today) == (0, 0)
    assert fun.streak([date(2025, 12, 29), date(2026, 1, 5)], date(2026, 1, 6)) == (2, 2)  # across new year


def test_fun_badges_leaderboard(people):
    aarav, meera, zoya, outsider = people("aarav", "meera", "zoya", "outsider")
    s = squad_of(aarav, meera, zoya)
    empty = aarav.get(f"/squads/{s['id']}/fun").json()
    assert empty["streak"] == 0 and empty["badges"] == [] and len(empty["leaderboard"]) == 3
    plan_at(s["id"], meera, utcnow() - timedelta(hours=1), going=[zoya])
    plan_at(s["id"], aarav, utcnow() - timedelta(hours=1))  # only one person: not a hangout
    for _ in range(3):
        zoya.post(f"/squads/{s['id']}/messages", json={"text": "hi"})
    f = aarav.get(f"/squads/{s['id']}/fun").json()
    assert f["hangouts"] == 1 and f["streak"] == 1
    assert {b["title"]: b["user"]["username"] for b in f["badges"]}["Chatterbox"] == "zoya"
    assert {r["user"]["username"]: r["points"] for r in f["leaderboard"]} == {"meera": 15, "aarav": 10, "zoya": 8}
    assert outsider.get(f"/squads/{s['id']}/fun").status_code == 403


def test_fun_polls(people):
    aarav, meera, outsider = people("aarav", "meera", "outsider")
    s = squad_of(aarav, meera)
    p = aarav.post(f"/squads/{s['id']}/fun-polls", json={"question": "Who's most likely to miss the train?"}).json()
    assert all(x["votes"] is None for x in p["people"])  # hidden until you vote
    assert meera.get("/notifications").json()[0]["kind"] == "fun_poll"
    assert meera.post(f"/fun-polls/{p['id']}/vote", json={"user_id": outsider.id}).status_code == 422
    assert outsider.post(f"/fun-polls/{p['id']}/vote", json={"user_id": aarav.id}).status_code == 403
    meera.post(f"/fun-polls/{p['id']}/vote", json={"user_id": meera.id})
    r = meera.post(f"/fun-polls/{p['id']}/vote", json={"user_id": aarav.id}).json()  # changed her mind
    assert r["total"] == 1 and {x["username"]: x["votes"] for x in r["people"]} == {"aarav": 1, "meera": 0}
    assert aarav.get(f"/squads/{s['id']}/fun-polls").json()[0]["my_vote"] is None
    assert meera.delete(f"/fun-polls/{p['id']}").status_code == 403
    assert aarav.delete(f"/fun-polls/{p['id']}").status_code == 200


def test_wrapped(people):
    aarav, meera = people("aarav", "meera")
    s = squad_of(aarav, meera)
    pid = plan_at(s["id"], aarav, datetime(2025, 6, 7, 12), going=[meera])
    # 31 Dec 2025, 20:00 UTC is already 1 Jan 2026 in India
    plan_at(s["id"], aarav, datetime(2025, 12, 31, 20), going=[meera])
    w = aarav.get(f"/squads/{s['id']}/wrapped", params={"year": 2025}).json()
    assert w["hangouts"] == 1 and w["busiest_month"] == 6 and w["top_showed_up"]["count"] == 1
    assert aarav.get(f"/squads/{s['id']}/wrapped", params={"year": 2026}).json()["hangouts"] == 1
    blank = aarav.get(f"/squads/{s['id']}/wrapped", params={"year": 2019}).json()
    assert blank["hangouts"] == 0 and blank["busiest_month"] is None and blank["top_planner"] is None
    aarav.post(f"/squads/{s['id']}/expenses", json={"description": "Chai", "amount_paise": 9000, "paid_by": aarav.id,
                                                     "participants": [aarav.id, meera.id], "plan_id": pid})
    this_year = aarav.get(f"/squads/{s['id']}/wrapped", params={"year": fun.local_day(utcnow()).year}).json()
    assert this_year["spent_paise"] == 9000


def test_memories(people):
    aarav, meera = people("aarav", "meera")
    s = squad_of(aarav)
    today = fun.local_day(utcnow())
    if (today.month, today.day) == (2, 29):
        pytest.skip("no 29 Feb last year")
    pid = plan_at(s["id"], aarav, datetime(today.year - 1, today.month, today.day, 9))
    assert aarav.get("/memories").json() == []  # no photos
    aarav.post(f"/plans/{pid}/media", files=[("files", ("a.png", png(), "image/png"))])
    m = aarav.get("/memories").json()
    assert len(m) == 1 and m[0]["years"] == 1 and m[0]["pictures"]
    assert meera.get("/memories").json() == []


# ───────── 9. Discovery ─────────
def test_places(people, monkeypatch):
    (aarav,) = people("aarav")
    calls = []

    def fake(method, address, **kw):
        calls.append(address)
        if "nominatim" in address:
            return [] if kw["params"]["q"] == "nowhere" else [{"lat": "19.05", "lon": "72.83", "display_name": "Bandra, Mumbai"}]
        assert '["amenity"~"^(cafe|ice_cream)$"]' in kw["data"]["data"]
        return {"elements": [
            {"type": "way", "center": {"lat": 19.06, "lon": 72.83}, "tags": {"name": "Far Cafe", "website": "javascript:alert(1)"}},
            {"type": "node", "lat": 19.051, "lon": 72.83, "tags": {"name": "Near Cafe", "opening_hours": "24/7"}}]}
    monkeypatch.setattr(discover, "_get", fake)
    r = aarav.get("/discover/places", params={"area": "Bandra", "kind": "cafe"}).json()
    assert [p["name"] for p in r["places"]] == ["Near Cafe", "Far Cafe"] and r["places"][1]["website"] == ""
    assert "OpenStreetMap" in r["credit"]
    n = len(calls)
    aarav.get("/discover/places", params={"area": " bandra ", "kind": "cafe"})
    assert len(calls) == n  # cached
    assert aarav.get("/discover/places", params={"area": "nowhere"}).status_code == 404
    assert aarav.get("/discover/places").status_code == 422
    assert aarav.get("/discover/places", params={"area": "x", "kind": '"];'}).status_code == 422
    assert aarav.get("/discover/places", params={"lat": 19.123456, "lon": 72.8}).json()["area"]["lat"] == 19.12


def test_places_when_map_is_down(people, monkeypatch):
    (aarav,) = people("aarav")

    def down(*a, **k):
        raise discover.httpx.ConnectError("down")
    monkeypatch.setattr(discover, "_get", down)
    r = aarav.get("/discover/places", params={"area": "Bandra"})
    assert r.status_code == 503 and "busy" in r.json()["detail"]


# ───────── 10. Safety ─────────
def test_album_photos_dont_trip_the_flood_guard(client):
    codes = {client.get(f"/media/none{i}.jpg").status_code for i in range(80)}
    assert codes == {404}


def test_block_hides_both_ways(people, monkeypatch):
    monkeypatch.setattr("app.ratelimit.MAX_REQ_PER_SECOND", 1000)
    aarav, meera, zoya = people("aarav", "meera", "zoya")
    s = squad_of(aarav, meera, zoya)
    meera.post(f"/users/{aarav.id}/follow")
    post = aarav.post("/posts", data={"caption": "hi"}, files=[("files", ("a.png", png(), "image/png"))]).json()
    assert len(meera.get("/feed").json()) == 1
    zoya_post = zoya.post("/posts", data={"caption": "z"}, files=[("files", ("a.png", png(), "image/png"))]).json()
    meera.post(f"/posts/{zoya_post['id']}/comments", json={"text": "from meera"})
    aarav.post(f"/squads/{s['id']}/messages", json={"text": "before"})

    assert aarav.post(f"/users/{meera.id}/block").json()["blocked"]
    assert aarav.post(f"/users/{aarav.id}/block").status_code == 400
    for a, b in ((aarav, "meera"), (meera, "aarav")):
        assert a.get(f"/users/{b}").status_code == 404
        assert a.get("/users/search", params={"q": b}).json() == []
        assert b not in [u["username"] for u in a.get("/users/suggested").json()]
    assert meera.get("/feed").json() == []
    assert meera.get(f"/posts/{post['id']}").status_code == 404
    assert meera.post(f"/posts/{post['id']}/like").status_code == 404
    assert meera.post(f"/posts/{post['id']}/comments", json={"text": "x"}).status_code == 404
    assert meera.get(f"/users/{aarav.id}/posts").status_code == 404
    assert meera.post(f"/users/{aarav.id}/follow").status_code == 404
    assert aarav.get(f"/posts/{zoya_post['id']}/comments").json() == []
    assert len(zoya.get(f"/posts/{zoya_post['id']}/comments").json()) == 1  # others still see it

    before = len(meera.get("/notifications").json())
    aarav.post(f"/squads/{s['id']}/messages", json={"text": "@meera hey"})
    assert len(meera.get("/notifications").json()) == before
    assert meera.get(f"/squads/{s['id']}/messages").json()["messages"] == []
    assert len(zoya.get(f"/squads/{s['id']}/messages").json()["messages"]) == 2

    assert [u["username"] for u in aarav.get("/blocks").json()] == ["meera"] and meera.get("/blocks").json() == []
    meera.delete(f"/users/{aarav.id}/block")  # the blocked person can't undo it
    assert meera.get("/users/aarav").status_code == 404
    aarav.delete(f"/users/{meera.id}/block")
    assert meera.get("/users/aarav").status_code == 200


def test_two_step_login(client, people, monkeypatch):
    (aarav,) = people("aarav")
    now = [1_800_000_000]
    monkeypatch.setattr(totp.time, "time", lambda: now[0])
    good = lambda secret: totp.code_at(secret, now[0] // 30)
    creds = {"login": "aarav", "password": "secret123"}

    assert aarav.post("/auth/2fa/setup", json={"password": "wrong"}).status_code == 403
    secret = aarav.post("/auth/2fa/setup", json={"password": "secret123"}).json()["secret"]
    assert "token" in client.post("/auth/login", json=creds).json()  # not on until confirmed
    assert aarav.post("/auth/2fa/enable", json={"code": "000000"}).status_code == 422
    recovery = aarav.post("/auth/2fa/enable", json={"code": good(secret)}).json()["recovery_codes"]
    assert len(recovery) == 8 and aarav.get("/auth/me").json()["two_step"] is True

    r = client.post("/auth/login", json=creds)
    assert r.json() == {"needs_code": True}  # no token leaks
    assert client.post("/auth/login", json={**creds, "code": good(secret)}).status_code == 401  # already used
    now[0] += 60
    code = good(secret)
    assert "token" in client.post("/auth/login", json={**creds, "code": code}).json()
    assert client.post("/auth/login", json={**creds, "code": code}).status_code == 401  # replay
    assert "token" in client.post("/auth/login", json={**creds, "code": recovery[0]}).json()
    assert client.post("/auth/login", json={**creds, "code": recovery[0]}).status_code == 401
    for _ in range(6):
        last = client.post("/auth/login", json={**creds, "code": "111111"})
    assert last.status_code == 429  # guessing codes locks the account
    with SessionLocal() as db:
        assert recovery[1] not in db.get(UserExtra, aarav.id).recovery_codes  # only hashes stored
    assert aarav.post("/auth/2fa/disable", json={"password": "secret123"}).json()["enabled"] is False


def test_totp_matches_the_standard():
    secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"  # RFC 6238 test key
    assert totp.code_at(secret, 59 // 30) == "287082"
    assert totp.code_at(secret, 1111111109 // 30) == "081804"


def test_live_location(people):
    aarav, meera, outsider = people("aarav", "meera", "outsider")
    s = squad_of(aarav, meera)
    later = plan_at(s["id"], aarav, utcnow() + timedelta(days=2))
    soon = plan_at(s["id"], aarav, utcnow() + timedelta(minutes=30))
    spot = {"lat": 19.05, "lon": 72.83}
    assert aarav.put(f"/plans/{later}/location", json=spot).status_code == 409
    assert aarav.put(f"/plans/{soon}/location", json={"lat": 123, "lon": 0}).status_code == 422
    assert aarav.put(f"/plans/{soon}/location", json=spot).json()["sharing"]
    assert meera.get(f"/plans/{soon}/locations").json()["people"][0]["lat"] == 19.05
    assert outsider.get(f"/plans/{soon}/locations").status_code == 403
    assert outsider.put(f"/plans/{soon}/location", json=spot).status_code == 403
    with SessionLocal() as db:  # phone went offline
        db.query(LiveLocation).update({"updated_at": utcnow() - timedelta(minutes=45)})
        db.commit()
        assert meera.get(f"/plans/{soon}/locations").json()["people"] == []
        assert notifications.forget_old_locations(db) == 1
    aarav.put(f"/plans/{soon}/location", json=spot)
    aarav.delete(f"/plans/{soon}/location")
    with SessionLocal() as db:
        assert db.query(LiveLocation).count() == 0  # really deleted
    aarav.put(f"/plans/{soon}/location", json=spot)
    meera.post(f"/users/{aarav.id}/block")
    assert meera.get(f"/plans/{soon}/locations").json()["people"] == []


# ───────── 11. Admin & business ─────────
def test_admin_is_locked(client, people, monkeypatch):
    monkeypatch.setattr("app.ratelimit.MAX_REQ_PER_SECOND", 1000)
    aarav, boss = people("aarav", "boss")
    make_admin(boss)
    paths = [("GET", p) for p in ("stats", "reports", "users", "flags", "deals", "feedback", "errors")]
    paths += [("POST", "reports/1"), ("POST", "users/1/ban"), ("PUT", "flags/fun"), ("POST", "deals"), ("DELETE", "deals/1"),
              ("DELETE", "errors/1")]
    for method, p in paths:
        assert client.request(method, f"/admin/api/{p}", json={}).status_code == 401, p
        assert client.request(method, f"/admin/api/{p}", json={}, headers=aarav.h).status_code == 403, p
    aarav.patch("/users/me", json={"is_admin": True})
    assert aarav.get("/auth/me").json()["is_admin"] is False
    assert boss.get("/admin/api/stats").json()["users"] == 2
    assert boss.get("/admin/api/stats").json()["daily"][-1]["active"] == 2
    assert client.get("/admin").status_code == 200


def test_report_remove_and_suspend(client, people):
    aarav, meera, outsider, boss = people("aarav", "meera", "outsider", "boss")
    make_admin(boss)
    s = squad_of(aarav, meera)
    msg = meera.post(f"/squads/{s['id']}/messages", json={"text": "rude"}).json()
    body = {"kind": "message", "target_id": msg["id"], "reason": "harassment"}
    assert outsider.post("/reports", json=body).status_code == 403  # can't see it, can't report it
    aarav.post("/reports", json=body)
    aarav.post("/reports", json=body)
    [r] = boss.get("/admin/api/reports").json()  # counted once
    assert r["text"] == "rude" and r["owner"]["username"] == "meera"
    boss.post(f"/admin/api/reports/{r['id']}", json={"action": "remove"})
    assert aarav.get(f"/squads/{s['id']}/messages").json()["messages"][0]["text"] == "Removed by LinkUp"
    post = meera.post("/posts", data={"caption": "bad"}, files=[("files", ("a.png", png(), "image/png"))]).json()
    aarav.post("/reports", json={"kind": "post", "target_id": post["id"], "reason": "spam"})
    rid = boss.get("/admin/api/reports").json()[0]["id"]
    boss.post(f"/admin/api/reports/{rid}", json={"action": "remove"})
    assert meera.get(f"/posts/{post['id']}").status_code == 404 and boss.get("/admin/api/reports").json() == []

    boss.post(f"/admin/api/users/{meera.id}/ban", json={"banned": True})
    assert meera.get("/feed").status_code == 401
    assert client.post("/auth/login", json={"login": "meera", "password": "secret123"}).status_code == 403
    with pytest.raises(Exception):
        with client.websocket_connect("/ws") as ws:
            ws.send_json({"type": "auth", "token": meera.token})
            ws.receive_text()
    assert boss.post(f"/admin/api/users/{boss.id}/ban", json={"banned": True}).status_code == 422
    boss.post(f"/admin/api/users/{meera.id}/ban", json={"banned": False})
    assert meera.get("/feed").status_code == 200


def test_flags_deals_feedback_errors(client, people, monkeypatch):
    monkeypatch.setattr("app.ratelimit.MAX_REQ_PER_SECOND", 1000)
    aarav, boss = people("aarav", "boss")
    make_admin(boss)
    assert all(aarav.get("/config").json()["features"].values())
    boss.put("/admin/api/flags/discover", json={"percent": 0})
    assert aarav.get("/config").json()["features"]["discover"] is False
    from app.routers.platform import flag_on
    assert 350 < sum(flag_on("fun", 40, u) for u in range(1000)) < 450
    assert boss.post("/admin/api/deals", json={"title": "20% off", "link": "javascript:alert(1)"}).status_code == 422
    boss.post("/admin/api/deals", json={"title": "20% off for squads", "place": "Cafe"})
    assert aarav.get("/discover/deals").json()[0]["title"] == "20% off for squads"
    aarav.post("/feedback", json={"text": "love it", "rating": 5})
    assert boss.get("/admin/api/feedback").json()[0]["rating"] == 5
    for _ in range(40):
        client.post("/client-errors", json={"message": "Null check", "platform": "android"})
    [e] = boss.get("/admin/api/errors").json()
    assert e["count"] == 30  # one line, and capped per hour


def test_server_crash_is_logged_without_details(people, monkeypatch):
    from fastapi.testclient import TestClient
    from app.main import app
    aarav, boss = people("aarav", "boss")
    make_admin(boss)
    monkeypatch.setattr("app.routers.fun.tally", lambda *a, **k: 1 / 0)
    s = squad_of(aarav)
    with TestClient(app, raise_server_exceptions=False) as quiet:
        r = quiet.get(f"/squads/{s['id']}/fun", headers=aarav.h)
    assert r.status_code == 500 and "ZeroDivision" not in r.text
    assert boss.get("/admin/api/errors").json()[0]["message"] == "GET /squads/{squad_id}/fun: ZeroDivisionError"


def test_plus_billing(client, people, monkeypatch):
    aarav, meera = people("aarav", "meera")
    assert aarav.post("/plus/checkout").status_code == 409  # off without keys…
    assert aarav.get("/config").json()["plus"]["active"] is True  # …and the extras are free
    for k, v in (("RAZORPAY_KEY_ID", "k"), ("RAZORPAY_KEY_SECRET", "s")):
        monkeypatch.setattr(config, k, v)
        monkeypatch.setattr("app.common." + k, v)
    monkeypatch.setattr(config, "RAZORPAY_WEBHOOK_SECRET", "hook")
    state = {"status": "created", "amount_paid": 0}
    monkeypatch.setattr("app.routers.platform._razorpay", lambda m, p, **k: {
        "id": "plink_1", "short_url": "https://rzp.io/x"} if m == "POST" else state)
    assert aarav.get("/config").json()["plus"]["active"] is False
    assert aarav.post("/plus/checkout").json()["url"].startswith("https://rzp.io")
    assert aarav.post("/plus/check").json()["active"] is False  # not paid yet

    event = json.dumps({"event": "payment_link.paid", "payload": {"payment_link": {"entity": {"id": "plink_1", "amount_paid": 4900}}}})
    assert client.post("/plus/webhook", content=event, headers={"x-razorpay-signature": "forged"}).status_code == 400
    assert client.post("/plus/webhook", content=event).status_code == 400
    sig = hmac.new(b"hook", event.encode(), hashlib.sha256).hexdigest()
    for _ in range(3):  # Razorpay may repeat itself
        assert client.post("/plus/webhook", content=event, headers={"x-razorpay-signature": sig}).status_code == 200
    state.update(status="paid", amount_paid=4900)
    plus = aarav.post("/plus/check").json()
    days = (datetime.fromisoformat(plus["until"].rstrip("Z")) - utcnow()).days
    assert plus["active"] and days == 29  # 30 days once, not 4 times
    assert meera.get("/config").json()["plus"]["active"] is False


def test_webhook_closed_without_secret(client):
    sig = hmac.new(b"", b"{}", hashlib.sha256).hexdigest()
    assert client.post("/plus/webhook", content="{}", headers={"x-razorpay-signature": sig}).status_code == 400


# ───────── 12 and the extras ─────────
def test_notification_choices(people):
    aarav, meera = people("aarav", "meera")
    assert aarav.put("/notifications/prefs", json={"muted": ["social", "nonsense"]}).json()["muted"] == ["social"]
    meera.post(f"/users/{aarav.id}/follow")
    assert aarav.get("/notifications").json() == []
    assert aarav.get("/auth/me").json()["muted"] == ["social"]


def test_weekly_plan_repeats_once(people):
    aarav, meera = people("aarav", "meera")
    s = squad_of(aarav, meera)
    assert aarav.post(f"/squads/{s['id']}/plans", json={"title": "Football", "repeat_weekly": True}).status_code == 422
    start = utcnow() - timedelta(days=15)
    plan_at(s["id"], aarav, start, repeat_weekly=True)
    with SessionLocal() as db:
        assert notifications.repeat_weekly_once(db) == 1
        assert notifications.repeat_weekly_once(db) == 0
    plans = aarav.get(f"/squads/{s['id']}/plans").json()
    assert len(plans) == 2 and plans[0]["repeat_weekly"]
    assert datetime.fromisoformat(plans[0]["starts_at"].rstrip("Z")) == start + timedelta(days=21)  # next one ahead of now
    assert aarav.patch(f"/plans/{plans[0]['id']}", json={"stop_repeating": True}).json()["repeat_weekly"] is False


def test_weekly_summary(people):
    aarav, meera = people("aarav", "meera")
    s = squad_of(aarav)
    plan_at(s["id"], aarav, utcnow() + timedelta(days=2))
    with SessionLocal() as db:
        assert notifications.weekly_summary_once(db) == 1
        assert notifications.weekly_summary_once(db) == 0


def test_squad_colour_and_size(people, monkeypatch):
    aarav, meera, zoya = people("aarav", "meera", "zoya")
    s = squad_of(aarav, meera)
    assert s["color"] == "blue"
    assert aarav.patch(f"/squads/{s['id']}", json={"color": "violet"}).json()["color"] == "violet"
    assert meera.patch(f"/squads/{s['id']}", json={"color": "mint"}).status_code == 403
    monkeypatch.setattr("app.routers.squads.PLUS_SQUAD_SIZE", 2)
    assert zoya.post("/squads/join", json={"code": s["invite_code"]}).status_code == 409


def test_legal_pages_and_delete_cleans_up(client, people):
    aarav, meera = people("aarav", "meera")
    assert "Privacy policy" in client.get("/privacy").text and "Terms" in client.get("/terms").text
    make_admin(aarav)
    aarav.post(f"/users/{meera.id}/block")
    aarav.post("/users/me/delete", json={"password": "secret123"})
    with SessionLocal() as db:
        assert db.get(UserExtra, aarav.id) is None
    assert meera.get("/auth/me").json()["hidden_ids"] == []


def test_old_database_still_works(tmp_path):
    """Someone upgrading from the 1–7 version keeps their data: we only ever add tables."""
    import sqlite3
    from sqlalchemy import create_engine, inspect
    from app.database import Base
    old = {"users", "follows", "squads", "memberships", "plans"}
    eng = create_engine(f"sqlite:///{tmp_path}/old.db")
    Base.metadata.create_all(eng, tables=[t for n, t in Base.metadata.tables.items() if n in old])
    con = sqlite3.connect(tmp_path / "old.db")
    con.execute("INSERT INTO users (email, username, name, password_hash, bio, created_at) VALUES ('a@b.c','a','A','x','','2026-01-01')")
    con.commit()
    Base.metadata.create_all(eng)
    assert "user_extras" in inspect(eng).get_table_names()
    assert con.execute("SELECT count(*) FROM users").fetchone() == (1,)


# ───────── Security ─────────
def test_password_change_ends_other_logins(client, people):
    (aarav,) = people("aarav")
    old = dict(aarav.h)
    assert aarav.post("/auth/password", json={"current": "wrong", "new": "chai and rain"}).status_code == 403
    assert aarav.post("/auth/password", json={"current": "secret123", "new": "password123"}).status_code == 422
    r = aarav.post("/auth/password", json={"current": "secret123", "new": "chai and rain"}).json()
    assert client.get("/auth/me", headers=old).status_code == 401  # a stolen login is dead
    assert client.get("/auth/me", headers={"Authorization": f"Bearer {r['token']}"}).status_code == 200
    assert client.post("/auth/login", json={"login": "aarav", "password": "secret123"}).status_code == 401
    t2 = client.post("/auth/login", json={"login": "aarav", "password": "chai and rain"}).json()["token"]
    h2 = {"Authorization": f"Bearer {t2}"}
    t3 = client.post("/auth/logout-others", headers=h2).json()["token"]
    assert client.get("/auth/me", headers=h2).status_code == 401
    assert client.get("/auth/me", headers={"Authorization": f"Bearer {t3}"}).status_code == 200


def test_password_prompts_cant_be_guessed_forever(people):
    (aarav,) = people("aarav")
    codes = [aarav.post("/users/me/delete", json={"password": f"guess{i}"}).status_code for i in range(7)]
    assert codes[:5] == [403] * 5 and codes[-1] == 429


def test_forged_tokens(client, people):
    import jwt
    (aarav,) = people("aarav")
    exp = int(time.time()) + 999
    for bad in (jwt.encode({"sub": str(aarav.id), "exp": exp}, "x" * 32, algorithm="HS256"),
                jwt.encode({"sub": str(aarav.id), "exp": exp}, None, algorithm="none"),
                jwt.encode({"sub": str(aarav.id)}, config.SECRET_KEY, algorithm="HS256"),  # never expires
                jwt.encode({"sub": str(aarav.id), "exp": 1}, config.SECRET_KEY, algorithm="HS256")):
        assert client.get("/auth/me", headers={"Authorization": f"Bearer {bad}"}).status_code == 401


def test_deleted_account_token_dies(people):
    (aarav,) = people("aarav")
    aarav.post("/users/me/delete", json={"password": "secret123"})
    assert aarav.get("/auth/me").status_code == 401


def test_disguised_uploads(people):
    (aarav,) = people("aarav")
    page = b"<html><script>alert(1)</script></html>"
    for name, kind in (("a.png", "image/png"), ("a.mp4", "video/mp4"), ("a.svg", "image/svg+xml"), ("a.html", "text/html")):
        assert aarav.post("/posts", files=[("files", (name, page, kind))]).status_code == 415, name
    r = aarav.post("/posts", files=[("files", ("a.mp4", b"\0\0\0\x18ftypmp42" + b"\0" * 50, "video/mp4"))])
    assert r.status_code == 201
    got = aarav.get(r.json()["media"][0]["url"])
    assert got.headers["x-content-type-options"] == "nosniff" and got.headers["content-type"] == "video/mp4"


def test_strangers_get_nothing_from_a_squad(people, monkeypatch):
    """Every squad and plan address, tried by someone who isn't in the squad."""
    monkeypatch.setattr("app.ratelimit.MAX_REQ_PER_SECOND", 10_000)
    aarav, stranger = people("aarav", "stranger")
    s = squad_of(aarav)
    p = aarav.post(f"/squads/{s['id']}/plans", json={"title": "Secret", "options": ["a", "b"], "checklist": ["x"]}).json()
    e = aarav.post(f"/squads/{s['id']}/expenses", json={"description": "x", "amount_paise": 100, "paid_by": aarav.id,
                                                         "participants": [aarav.id]}).json()
    m = aarav.post(f"/squads/{s['id']}/messages", json={"text": "hi"}).json()
    f = aarav.post(f"/squads/{s['id']}/fun-polls", json={"question": "Who is late?"}).json()
    sq, pl = f"/squads/{s['id']}", f"/plans/{p['id']}"
    tries = [("GET", sq), ("PATCH", sq), ("POST", sq + "/rotate-code"), ("POST", sq + "/leave"), ("GET", sq + "/plans"),
             ("GET", sq + "/messages"), ("GET", sq + "/expenses"), ("GET", sq + "/expenses.csv"), ("GET", sq + "/balances"),
             ("GET", sq + "/fun"), ("GET", sq + "/fun-polls"), ("GET", sq + "/wrapped"), ("DELETE", sq + f"/members/{aarav.id}"),
             ("GET", pl), ("PATCH", pl), ("DELETE", pl), ("GET", pl + "/media"), ("GET", pl + "/locations"), ("POST", pl + "/nudge"),
             ("POST", pl + f"/options/{p['poll']['options'][0]['id']}/vote"), ("PATCH", f"/checklist/{p['checklist'][0]['id']}"),
             ("DELETE", f"/expenses/{e['id']}"), ("POST", f"/messages/{m['id']}/pin"), ("DELETE", f"/messages/{m['id']}"),
             ("DELETE", f"/fun-polls/{f['id']}")]
    for method, path in tries:
        r = stranger.c.request(method, path, json={}, headers=stranger.h)
        assert r.status_code == 403, (method, path, r.status_code)



def test_every_address_needs_login(client, monkeypatch):
    """Goes through ALL addresses the server has, so a new one can't be left open by mistake."""
    monkeypatch.setattr("app.ratelimit.MAX_REQ_PER_SECOND", 10_000)
    open_to_all = {"/auth/signup", "/auth/login", "/health", "/privacy", "/terms", "/admin", "/client-errors", "/plus/webhook",
                   "/docs", "/docs/oauth2-redirect", "/openapi.json"}
    from app.main import app
    checked = 0
    schema = app.openapi()["paths"]
    for path, methods in schema.items():
        if path in open_to_all:
            continue
        for method in methods:
            r = client.request(method.upper(), re.sub(r"{\w+}", "1", path), json={})
            assert r.status_code == 401, (method, path, r.status_code)
            checked += 1
    assert checked > 80


def test_expense_report(people):
    aarav, meera = people("aarav", "meera")
    s = squad_of(aarav, meera)
    aarav.post(f"/squads/{s['id']}/expenses", json={"description": "=HYPERLINK(1)", "amount_paise": 10001, "paid_by": aarav.id,
                                                     "participants": [aarav.id, meera.id]})
    r = meera.get(f"/squads/{s['id']}/expenses.csv")
    line = r.text.splitlines()[1]
    assert "'=HYPERLINK(1)" in line and line.endswith("100.01,50.01,50.00")


def test_production_refuses_weak_key():
    import os
    import subprocess
    import sys
    env = {**os.environ, "LINKUP_ENV": "production"}
    env.pop("SECRET_KEY", None)
    r = subprocess.run([sys.executable, "-c", "import app.config"], env=env, capture_output=True, text=True)
    assert r.returncode != 0 and "SECRET_KEY" in r.stderr
    env["SECRET_KEY"] = "k" * 40
    assert subprocess.run([sys.executable, "-c", "import app.config"], env=env).returncode == 0


def test_plans_are_listed_soonest_first(people):
    (aarav,) = people("aarav")
    s = squad_of(aarav)
    old, later, soon, older = (plan_at(s["id"], aarav, utcnow() + timedelta(days=n)) for n in (-2, 9, 1, -30))
    undated = aarav.post(f"/squads/{s['id']}/plans", json={"title": "Someday"}).json()["id"]
    assert [p["id"] for p in aarav.get(f"/squads/{s['id']}/plans").json()] == [soon, later, undated, old, older]


# ───────── Smooth video ─────────
def test_phone_video_starts_fast_and_forgets_where_it_was_filmed(people):
    from pathlib import Path
    from app.video import boxes, prepare
    raw = (Path(__file__).parent / "phone.mp4").read_bytes()  # index at the end + GPS, like phones make
    order = lambda d: [b[0] for b in boxes(d, 0, len(d))]
    assert order(raw).index(b"moov") > order(raw).index(b"mdat") and b"+19.07" in raw
    (aarav,) = people("aarav")
    r = aarav.post("/posts", files=[("files", ("a.mp4", raw, "video/mp4"))]).json()
    got = aarav.get(r["media"][0]["url"])
    out = got.content
    assert order(out).index(b"moov") < order(out).index(b"mdat") and b"+19.07" not in out and len(out) == len(raw)
    assert "immutable" in got.headers["cache-control"]
    part = aarav.c.get(r["media"][0]["url"], headers={"Range": "bytes=0-99"})
    assert part.status_code == 206 and len(part.content) == 100  # phones load videos piece by piece
    assert b"".join(prepare(out)) == out  # doing it twice changes nothing


def test_broken_videos_never_crash_the_server():
    import random
    from pathlib import Path
    from app.video import prepare
    raw = (Path(__file__).parent / "phone.mp4").read_bytes()
    rnd = random.Random(7)
    moov = raw.index(b"moov")
    for _ in range(3000):
        bad = bytearray(raw)
        for _ in range(rnd.randint(1, 6)):
            bad[rnd.choice([rnd.randrange(64), rnd.randrange(moov - 4, len(raw))])] = rnd.randrange(256)
        bad = bytes(bad[:rnd.randrange(8, len(bad))] if rnd.random() < .3 else bad)
        assert len(b"".join(prepare(bad))) == len(bad)
    assert b"".join(prepare(b"\0\0\0\x08moov" * 50_000))
