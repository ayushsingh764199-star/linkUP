"""One test group per feature area (1–7). CI runs all of these on every push.

Run:  pytest -v
"""
from datetime import datetime, timedelta, timezone

from tests.conftest import png


# ───────── 1. Accounts & profiles ─────────
def test_signup_login_and_rules(client, people):
    (aarav,) = people("aarav")
    assert client.get("/auth/me").status_code == 401  # no token → not allowed
    assert aarav.get("/auth/me").json()["username"] == "aarav"

    bad = {"email": "x@test.com", "username": "x", "name": "X", "password": "secret123", "is_adult": True}
    assert client.post("/auth/signup", json=bad).status_code == 422  # username too short
    assert client.post("/auth/signup", json={**bad, "username": "xyz", "is_adult": False}).status_code == 422
    assert client.post("/auth/signup", json={**bad, "username": "aarav"}).status_code == 409  # taken
    assert client.post("/auth/signup", json={**bad, "username": "xyz", "password": "short"}).status_code == 422

    assert client.post("/auth/login", json={"login": "aarav", "password": "nope"}).status_code == 401
    assert client.post("/auth/login", json={"login": "AARAV@test.com", "password": "secret123"}).status_code == 200


def test_profile_follow_search_avatar(people):
    aarav, meera = people("aarav", "meera")
    r = aarav.patch("/users/me", json={"bio": "chai > coffee", "upi_id": "aarav@okaxis", "username": "aarav.wav"})
    assert r.json()["username"] == "aarav.wav" and r.json()["upi_id"] == "aarav@okaxis"
    assert aarav.patch("/users/me", json={"upi_id": "nope"}).status_code == 422

    r = aarav.post("/users/me/avatar", files={"file": ("me.png", png(), "image/png")})
    assert r.json()["avatar"].startswith("/media/avatars/")
    assert aarav.post("/users/me/avatar", files={"file": ("x.txt", b"hi", "text/plain")}).status_code == 415

    assert meera.post(f"/users/{aarav.id}/follow").json()["is_following"] is True
    prof = aarav.get("/users/meera").json()
    assert prof["follows_you"] is True and prof["is_following"] is False
    assert aarav.get("/users/aarav.wav").json()["followers"] == 1
    assert [u["username"] for u in meera.get("/users/search", params={"q": "aar"}).json()] == ["aarav.wav"]
    assert aarav.get("/notifications").json()[0]["kind"] == "follow"
    assert meera.delete(f"/users/{aarav.id}/follow").json()["is_following"] is False


def test_export_and_delete_account(client, people):
    aarav, meera = people("aarav", "meera")
    aarav.post("/posts", data={"caption": "hi"}, files=[("files", ("a.png", png(), "image/png"))])
    data = aarav.get("/users/me/export").json()
    assert data["posts"][0]["caption"] == "hi"
    assert aarav.post("/users/me/delete", json={"password": "wrong"}).status_code == 403
    assert aarav.post("/users/me/delete", json={"password": "secret123"}).json()["deleted"]
    assert client.post("/auth/login", json={"login": "aarav", "password": "secret123"}).status_code == 401
    assert meera.get("/feed").json() == []


# ───────── Posts & feed (Instagram part of profiles) ─────────
def test_posts_feed_likes_comments(people):
    aarav, meera, zoya = people("aarav", "meera", "zoya")
    r = meera.post("/posts", data={"caption": "Goa!!"},
                   files=[("files", ("1.png", png(), "image/png")), ("files", ("2.png", png((255, 0, 0)), "image/png"))])
    assert r.status_code == 201 and len(r.json()["media"]) == 2
    post_id = r.json()["id"]

    assert aarav.get("/feed").json() == []  # not following yet
    aarav.post(f"/users/{meera.id}/follow")
    assert aarav.get("/feed").json()[0]["caption"] == "Goa!!"

    assert aarav.post(f"/posts/{post_id}/like").json()["likes"] == 1
    assert aarav.post(f"/posts/{post_id}/like").json()["likes"] == 1  # liking twice doesn't double count
    c = zoya.post(f"/posts/{post_id}/comments", json={"text": "jealous"}).json()
    assert meera.get(f"/posts/{post_id}").json()["comments"] == 1
    assert aarav.delete(f"/comments/{c['id']}").status_code == 403
    assert meera.delete(f"/comments/{c['id']}").status_code == 200  # post owner can remove comments
    assert aarav.delete(f"/posts/{post_id}").status_code == 403
    assert meera.delete(f"/posts/{post_id}").json()["deleted"]


# ───────── 2. Squads ─────────
def test_squads_join_roles_leave(people):
    aarav, meera, rando = people("aarav", "meera", "rando")
    s = aarav.post("/squads", json={"name": "Goa Gang", "emoji": "🌴"}).json()
    assert s["my_role"] == "admin" and len(s["invite_code"]) == 6
    assert meera.post("/squads/join", json={"code": s["invite_code"].lower()}).status_code == 200
    assert meera.post("/squads/join", json={"code": "ZZZZZZ"}).status_code == 404
    assert rando.get(f"/squads/{s['id']}").status_code == 403

    assert meera.patch(f"/squads/{s['id']}", json={"name": "hacked"}).status_code == 403
    assert meera.patch(f"/squads/{s['id']}", json={"muted": True}).json()["muted"] is True
    old = s["invite_code"]
    assert aarav.post(f"/squads/{s['id']}/rotate-code").json()["invite_code"] != old

    aarav.post(f"/squads/{s['id']}/leave")
    assert meera.get(f"/squads/{s['id']}").json()["my_role"] == "admin"  # admin handed over


# ───────── 3. Plans & polls ─────────
def make_squad(owner, *others):
    s = owner.post("/squads", json={"name": "Goa Gang"}).json()
    for o in others:
        o.post("/squads/join", json={"code": s["invite_code"]})
    return s["id"]


def test_plan_poll_rsvp_checklist(people):
    aarav, meera, rohan = people("aarav", "meera", "rohan")
    sid = make_squad(aarav, meera, rohan)
    soon = (datetime.now(timezone.utc) + timedelta(days=7)).isoformat()
    p = aarav.post(f"/squads/{sid}/plans", json={
        "title": "Goa trip", "location": "Baga", "starts_at": soon, "poll_question": "When?",
        "options": ["Dec 26", "Jan 2", "Jan 2", " "], "checklist": ["Speaker", "Snacks"]}).json()
    assert [o["label"] for o in p["poll"]["options"]] == ["Dec 26", "Jan 2"]
    assert p["my_rsvp"] == "in"
    assert any(n["kind"] == "plan_new" for n in meera.get("/notifications").json())

    opt = p["poll"]["options"][0]["id"]
    assert meera.post(f"/plans/{p['id']}/options/{opt}/vote").json()["poll"]["options"][0]["votes"] == 1
    assert meera.post(f"/plans/{p['id']}/options/{opt}/vote").json()["poll"]["options"][0]["votes"] == 0
    assert rohan.put(f"/plans/{p['id']}/rsvp", json={"status": "maybe"}).json()["rsvps"]["maybe"] == [rohan.id]
    assert rohan.put(f"/plans/{p['id']}/rsvp", json={"status": "lol"}).status_code == 422

    item = p["checklist"][0]["id"]
    r = rohan.patch(f"/checklist/{item}", json={"claim": True}).json()
    assert r["checklist"][0]["claimed_by"]["id"] == rohan.id
    assert aarav.get("/plans/upcoming").json()[0]["title"] == "Goa trip"
    assert aarav.post(f"/plans/{p['id']}/nudge").json()["nudged"] == 1  # only meera hasn't voted or RSVPd
    assert meera.delete(f"/plans/{p['id']}").status_code == 403


def test_poll_closes_and_picks_winner(people):
    aarav, meera = people("aarav", "meera")
    sid = make_squad(aarav, meera)
    p = aarav.post(f"/squads/{sid}/plans", json={"title": "Movie", "options": ["Sat", "Sun"]}).json()
    sun = p["poll"]["options"][1]["id"]
    meera.post(f"/plans/{p['id']}/options/{sun}/vote")
    from app.database import SessionLocal
    from app.models import Plan, utcnow
    with SessionLocal() as db:  # pretend the deadline passed
        db.get(Plan, p["id"]).poll_closes_at = utcnow() - timedelta(minutes=1)
        db.commit()
    got = aarav.get(f"/plans/{p['id']}").json()["poll"]
    assert got["closed"] and got["winner"]["label"] == "Sun"
    assert aarav.post(f"/plans/{p['id']}/options/{sun}/vote").status_code == 409


def test_reminders(people):
    aarav, meera = people("aarav", "meera")
    sid = make_squad(aarav, meera)
    soon = (datetime.now(timezone.utc) + timedelta(minutes=90)).isoformat()
    p = aarav.post(f"/squads/{sid}/plans", json={"title": "Dinner", "starts_at": soon}).json()
    meera.put(f"/plans/{p['id']}/rsvp", json={"status": "in"})
    from app.database import SessionLocal
    from app.routers.notifications import run_reminders_once
    with SessionLocal() as db:
        assert run_reminders_once(db) == 1
        assert run_reminders_once(db) == 0  # never twice
    assert any(n["kind"] == "reminder" for n in meera.get("/notifications").json())


# ───────── 4. Money ─────────
def test_split_balances_settle(people):
    aarav, meera, rohan = people("aarav", "meera", "rohan")
    meera.patch("/users/me", json={"upi_id": "meera@okicici"})
    sid = make_squad(aarav, meera, rohan)
    everyone = [aarav.id, meera.id, rohan.id]

    # ₹100 split 3 ways = 33.34 + 33.33 + 33.33 — the paise always add up exactly
    e = meera.post(f"/squads/{sid}/expenses", json={"description": "Dinner", "amount_paise": 10000,
                                                    "paid_by": meera.id, "participants": everyone}).json()
    assert sum(s["amount_paise"] for s in e["shares"]) == 10000

    aarav.post(f"/squads/{sid}/expenses", json={"description": "Scooter", "amount_paise": 60000, "paid_by": aarav.id,
                                                "participants": [aarav.id, rohan.id], "split": "percent",
                                                "values": {str(aarav.id): 50, str(rohan.id): 50}})
    bad = aarav.post(f"/squads/{sid}/expenses", json={"description": "x", "amount_paise": 1000, "paid_by": aarav.id,
                                                      "participants": everyone, "split": "exact",
                                                      "values": {str(aarav.id): 100}})
    assert bad.status_code == 422

    b = rohan.get(f"/squads/{sid}/balances").json()
    nets = {m["user"]["id"]: m["net_paise"] for m in b["members"]}
    assert sum(nets.values()) == 0
    assert nets[rohan.id] == -(3333 + 30000)
    mine = [d for d in b["debts"] if d["from"]["id"] == rohan.id]
    to_meera = next(d for d in mine if d["to"]["id"] == meera.id)
    assert to_meera["upi_link"].startswith("upi://pay?pa=meera%40okicici")

    after = rohan.post(f"/squads/{sid}/settlements", json={"to_user_id": meera.id,
                                                           "amount_paise": to_meera["amount_paise"]}).json()
    assert not any(d["from"]["id"] == rohan.id and d["to"]["id"] == meera.id for d in after["debts"])
    assert rohan.post(f"/squads/{sid}/settlements", json={"from_user_id": aarav.id, "to_user_id": meera.id,
                                                          "amount_paise": 5}).status_code == 422


def test_simplify_debts():
    from app.routers.money import simplify, split_proportional
    # A owes B 10, B owes C 10 → simplified: A pays C directly (1 payment, not 2)
    assert simplify({1: -10, 2: 0, 3: 10}) == [(1, 3, 10)]
    assert sum(split_proportional(1001, {1: 1, 2: 1, 3: 1}).values()) == 1001


# ───────── 5. Photo dump ─────────
def test_photo_dump(people):
    aarav, meera, rando = people("aarav", "meera", "rando")
    sid = make_squad(aarav, meera)
    p = aarav.post(f"/squads/{sid}/plans", json={"title": "Goa"}).json()
    files = [("files", (f"{i}.png", png((i * 40, 100, 200)), "image/png")) for i in range(3)]
    up = meera.post(f"/plans/{p['id']}/media", files=files)
    assert up.status_code == 201 and up.json()[0]["thumb"].endswith("_t.jpg")
    assert rando.get(f"/plans/{p['id']}/media").status_code == 403
    assert len(aarav.get(f"/plans/{p['id']}/media").json()) == 3
    assert aarav.get(f"/plans/{p['id']}").json()["photo_count"] == 3
    mid = up.json()[0]["id"]
    assert aarav.delete(f"/media/{mid}").status_code == 200  # admin can remove
    thumb = up.json()[1]["thumb"]
    assert aarav.get(thumb).status_code == 200  # the file is actually served


# ───────── 6. Chat ─────────
def test_chat_and_live_websocket(client, people):
    aarav, meera = people("aarav", "meera")
    sid = make_squad(aarav, meera)
    with client.websocket_connect("/ws") as ws:
        ws.send_json({"type": "auth", "token": meera.token})
        assert ws.receive_json() == {"type": "ready"}
        m = aarav.post(f"/squads/{sid}/messages", json={"text": "hey @meera tickets?"}).json()
        event = ws.receive_json()
        assert event["type"] == "message" and event["message"]["text"] == "hey @meera tickets?"
        event = ws.receive_json()  # mention notification arrives live too
        assert event["type"] == "notification" and event["notification"]["kind"] == "mention"

        reply = meera.post(f"/squads/{sid}/messages", json={"text": "on it", "reply_to_id": m["id"]}).json()
        assert reply["reply_to"]["id"] == m["id"]
        assert meera.post(f"/messages/{m['id']}/react", json={"emoji": "❤️"}).json()["reactions"] == {"❤️": [meera.id]}
        assert meera.post(f"/messages/{m['id']}/pin").json()["pinned"]

    photo = aarav.post(f"/squads/{sid}/messages/photo", files={"file": ("p.png", png(), "image/png")}, data={"text": ""})
    assert photo.json()["image"].startswith("/media/chat/")
    hist = meera.get(f"/squads/{sid}/messages").json()
    assert len(hist["messages"]) == 3 and hist["pinned"][0]["id"] == m["id"]
    assert meera.get("/squads").json()[0]["unread"] >= 1
    meera.post(f"/squads/{sid}/read", json={"message_id": photo.json()["id"]})
    assert meera.get("/squads").json()[0]["unread"] == 0
    assert meera.delete(f"/messages/{m['id']}").status_code == 403


def test_websocket_rejects_bad_token(client):
    import pytest
    from starlette.websockets import WebSocketDisconnect
    with pytest.raises(WebSocketDisconnect):
        with client.websocket_connect("/ws") as ws:
            ws.send_json({"type": "auth", "token": "nope"})
            ws.receive_text()


# ───────── 7. Notifications ─────────
def test_notifications_inbox(people):
    aarav, meera = people("aarav", "meera")
    meera.post(f"/users/{aarav.id}/follow")
    assert aarav.get("/notifications/unread-count").json()["count"] == 1
    n = aarav.get("/notifications").json()[0]
    assert n["data"] == {"screen": "profile", "username": "meera"}
    aarav.post("/notifications/read-all")
    assert aarav.get("/notifications/unread-count").json()["count"] == 0


def test_health(client):
    assert client.get("/health").json()["status"] == "ok"


# ───────── Security ─────────
def test_login_lockout_after_wrong_passwords(client, people):
    people("aarav")
    for _ in range(5):
        assert client.post("/auth/login", json={"login": "aarav", "password": "guess"}).status_code == 401
    r = client.post("/auth/login", json={"login": "aarav", "password": "secret123"})
    assert r.status_code == 429  # locked — even the right password waits now
    assert "Retry-After" in r.headers


def test_signup_limit_per_ip(client):
    from app import ratelimit
    ratelimit.MAX_SIGNUPS_PER_IP = 2
    for i in range(2):
        assert client.post("/auth/signup", json={"email": f"b{i}@x.com", "username": f"bot{i}x", "name": "Bot",
                                                 "password": "secret123", "is_adult": True}).status_code == 201
    r = client.post("/auth/signup", json={"email": "b9@x.com", "username": "bot9x", "name": "Bot",
                                          "password": "secret123", "is_adult": True})
    assert r.status_code == 429


def test_flood_guard(client):
    from app import ratelimit
    old = ratelimit.MAX_REQ_PER_SECOND
    ratelimit.MAX_REQ_PER_SECOND = 10
    try:
        codes = [client.get("/auth/me").status_code for _ in range(25)]
        assert 429 in codes  # the burst got cut off
    finally:
        ratelimit.MAX_REQ_PER_SECOND = old
