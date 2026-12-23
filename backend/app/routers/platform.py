"""11–12. App settings, feature flags, feedback, crash reports, LinkUp+ billing, legal pages."""
import hashlib
import hmac
from datetime import timedelta

import httpx
from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from .. import config
from ..common import billing_on, extra, has_plus, iso
from ..database import get_db
from ..models import ErrorLog, FeatureFlag, Feedback, Payment, User, utcnow
from ..ratelimit import _Window, client_ip
from ..security import current_user

router = APIRouter(tags=["platform"])

# Features you can switch off or roll out to only some people from the admin page.
FLAGS = ("discover", "fun", "wrapped", "live_location")
_errors = _Window(3600)
_feedback = _Window(3600)


def flag_on(name: str, percent: int, user_id: int) -> bool:
    """The same person always lands in the same bucket (0–99), so a feature doesn't flicker."""
    bucket = int(hashlib.sha256(f"{name}:{user_id}".encode()).hexdigest(), 16) % 100
    return bucket < percent


def flag_percents(db: Session) -> dict[str, int]:
    saved = {f.name: f.percent for f in db.scalars(select(FeatureFlag))}
    return {n: saved.get(n, 100) for n in FLAGS}


@router.get("/config")
def app_config(me: User = Depends(current_user), db: Session = Depends(get_db)):
    x = extra(db, me.id)
    db.commit()
    return {"features": {n: flag_on(n, p, me.id) for n, p in flag_percents(db).items()},
            "plus": {"active": has_plus(db, me.id), "until": iso(x.plus_until), "billing_on": billing_on(),
                     "price_paise": config.PLUS_PRICE_PAISE, "days": config.PLUS_DAYS}}


# ───────── Feedback & crash reports ─────────
class FeedbackIn(BaseModel):
    text: str = Field(min_length=3, max_length=1000)
    rating: int = Field(default=0, ge=0, le=5)


@router.post("/feedback", status_code=201)
def send_feedback(body: FeedbackIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    if _feedback.add(f"u{me.id}") > 10:
        raise HTTPException(429, "Thanks! That's a lot of feedback, try again later")
    db.add(Feedback(user_id=me.id, text=body.text.strip(), rating=body.rating))
    db.commit()
    return {"thanks": True}


def log_error(db: Session, source: str, message: str, detail: str = "") -> None:
    """The same error is counted, not stored again and again."""
    message = message[:500]
    row = db.scalar(select(ErrorLog).where(ErrorLog.source == source, ErrorLog.message == message))
    if row:
        row.count, row.last_at, row.detail = row.count + 1, utcnow(), detail[:4000]
    else:
        db.add(ErrorLog(source=source, message=message, detail=detail[:4000]))
    db.commit()


class CrashIn(BaseModel):
    message: str = Field(min_length=1, max_length=2000)
    stack: str = Field(default="", max_length=20000)
    platform: str = Field(default="", max_length=30)


@router.post("/client-errors", status_code=201)
def client_error(body: CrashIn, request: Request, db: Session = Depends(get_db)):
    """The app sends its crashes here (works before login too, so it's limited per IP)."""
    if _errors.add(client_ip(request)) <= 30:
        log_error(db, "app", f"[{body.platform}] {body.message}", body.stack)
    return {"ok": True}


# ───────── LinkUp+ (Razorpay payment links) ─────────
def _razorpay(method: str, path: str, **kw) -> dict:
    try:
        r = httpx.request(method, f"https://api.razorpay.com/v1{path}", timeout=20,
                          auth=(config.RAZORPAY_KEY_ID, config.RAZORPAY_KEY_SECRET), **kw)
        r.raise_for_status()
        return r.json()
    except (httpx.HTTPError, ValueError):
        raise HTTPException(502, "The payment service didn't answer. Nothing was charged. Try again.")


def _mark_paid(db: Session, p: Payment) -> None:
    """Adds 30 days once per payment, however many times Razorpay tells us about it."""
    if p.status == "paid":
        return
    p.status = "paid"
    x = extra(db, p.user_id)
    x.plus_until = max(x.plus_until or utcnow(), utcnow()) + timedelta(days=config.PLUS_DAYS)
    db.commit()


@router.post("/plus/checkout")
def checkout(me: User = Depends(current_user), db: Session = Depends(get_db)):
    if not billing_on():
        raise HTTPException(409, "Payments aren't switched on yet. All Plus extras are free for now.")
    link = _razorpay("POST", "/payment_links", json={
        "amount": config.PLUS_PRICE_PAISE, "currency": "INR",
        "description": f"LinkUp+ for {config.PLUS_DAYS} days", "notes": {"user_id": str(me.id)}})
    db.add(Payment(user_id=me.id, link_id=link["id"], amount_paise=config.PLUS_PRICE_PAISE))
    db.commit()
    return {"url": link["short_url"], "link_id": link["id"]}


@router.post("/plus/check")
def check_payment(me: User = Depends(current_user), db: Session = Depends(get_db)):
    """The app calls this after you come back from paying. We ask Razorpay, never trust the phone."""
    if billing_on():
        for p in db.scalars(select(Payment).where(Payment.user_id == me.id, Payment.status == "created")
                            .order_by(Payment.id.desc()).limit(3)).all():
            got = _razorpay("GET", f"/payment_links/{p.link_id}")
            if got.get("status") == "paid" and got.get("amount_paid", 0) >= p.amount_paise:
                _mark_paid(db, p)
    return app_config(me, db)["plus"]


@router.post("/plus/webhook", include_in_schema=False)
async def webhook(request: Request, db: Session = Depends(get_db)):
    """Razorpay calls this when someone pays. The signature proves it's really Razorpay."""
    raw = await request.body()
    secret = config.RAZORPAY_WEBHOOK_SECRET
    good = hmac.new(secret.encode(), raw, hashlib.sha256).hexdigest()
    if not secret or not hmac.compare_digest(good.encode(), request.headers.get("x-razorpay-signature", "").encode()):
        raise HTTPException(400, "Bad signature")
    event = await request.json()
    if event.get("event") == "payment_link.paid":
        link = event["payload"]["payment_link"]["entity"]
        p = db.scalar(select(Payment).where(Payment.link_id == link["id"]))
        if p and link.get("amount_paid", 0) >= p.amount_paise:
            _mark_paid(db, p)
    return {"ok": True}


# ───────── Privacy policy & terms ─────────
def _page(title: str, body: str) -> HTMLResponse:
    contact = f"<p>Contact: {config.CONTACT_EMAIL}</p>" if config.CONTACT_EMAIL else ""
    return HTMLResponse(f"""<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>{title} · LinkUp</title>
<style>body{{font:16px/1.65 system-ui,sans-serif;max-width:680px;margin:0 auto;padding:32px 20px;color:#0e1726;background:#f4f9ff}}
h1{{font-size:30px}}h2{{font-size:19px;margin-top:30px}}@media(prefers-color-scheme:dark){{body{{color:#e8eef8;background:#0b111c}}}}</style>
<h1>{title}</h1><p>Last updated 24 December 2026</p>{body}{contact}</html>""")


@router.get("/privacy", response_class=HTMLResponse)
def privacy():
    return _page("Privacy policy", """
<p>LinkUp is for people aged 18 and over. This page says what we store and why.</p>
<h2>What we store</h2><ul>
<li>Your account: name, username, email, a scrambled (hashed) password, and a photo, bio and UPI ID if you add them.</li>
<li>What you make: posts, comments, messages, plans, votes, shared photos and videos, and expenses.</li>
<li>Your live location, only while you share it with a squad during a plan. It is deleted when you stop, and at the latest about 30 minutes after the last update. We keep no history.</li>
<li>The days you used the app, and technical details of crashes.</li></ul>
<h2>Who can see it</h2><ul>
<li>Your profile and posts can be seen by anyone signed in to LinkUp, except people you block.</li>
<li>Squad chats, plans, photos, money and live locations are shown to members of that squad.</li>
<li>People who run LinkUp can open content that was reported, to decide what to do about it.</li>
<li>Photo and video links are long and random, but anyone who has a link can open it.</li></ul>
<h2>Other companies</h2><ul>
<li>When you look for places, our server sends the area name or a rounded position (about 1 km) to OpenStreetMap services. Your name and IP address are not sent.</li>
<li>If you buy LinkUp+, Razorpay handles the payment. We never see your card or bank details.</li>
<li>We don't sell your data and there are no adverts.</li></ul>
<h2>Your choices</h2><ul>
<li>Download everything we store about you: Settings, Download my data.</li>
<li>Delete your account: Settings, Delete account. Your profile, posts, comments and message texts are removed. Expense amounts stay, under "Deleted user", so your friends' balances remain right.</li></ul>""")


@router.get("/terms", response_class=HTMLResponse)
def terms():
    return _page("Terms of use", """
<h2>Who can use LinkUp</h2><p>You must be 18 or older and give a real email address.</p>
<h2>Rules</h2><ul><li>Don't harass, threaten, scam or impersonate anyone.</li>
<li>Don't share nude or violent content, or photos of people who said no.</li>
<li>Don't share anything that breaks the law.</li></ul>
<p>We can remove content and suspend accounts that break these rules. You can report or block anyone.</p>
<h2>Money</h2><p>LinkUp works out who owes whom and opens your UPI app. It never holds or moves money. "Mark as paid" is a note between friends, not proof of payment.</p>
<h2>LinkUp+</h2><p>LinkUp+ is a one-time payment for 30 days. It does not renew by itself.</p>
<h2>Your content</h2><p>What you post stays yours. You allow LinkUp to store it and show it to the people you share it with.</p>
<h2>No guarantee</h2><p>LinkUp is offered as it is. Keep your own copies of photos that matter to you.</p>""")
