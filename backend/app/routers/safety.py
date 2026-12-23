"""10. Safety: block, report, two-step login, live location during a plan."""
from datetime import timedelta
from urllib.parse import quote

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from .. import totp
from ..common import extra, get_or_404, hidden_from, iso, member_ids, require_member, user_brief
from ..database import get_db
from ..models import (Block, Comment, DumpMedia, Follow, LiveLocation, Message, Plan, Post, Report, User, utcnow)
from ..realtime import hub
from ..security import confirm_password, current_user

router = APIRouter(tags=["safety"])


# ───────── Block ─────────
@router.get("/blocks")
def my_blocks(me: User = Depends(current_user), db: Session = Depends(get_db)):
    rows = db.scalars(select(User).join(Block, Block.blocked_id == User.id).where(Block.blocker_id == me.id))
    return [user_brief(u) for u in rows]


@router.post("/users/{user_id}/block")
def block(user_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Both sides stop seeing each other's posts, profile and messages, and unfollow each other."""
    get_or_404(db, User, user_id, "User")
    if user_id == me.id:
        raise HTTPException(400, "You can't block yourself")
    if not db.scalar(select(Block.id).where(Block.blocker_id == me.id, Block.blocked_id == user_id)):
        db.add(Block(blocker_id=me.id, blocked_id=user_id))
    db.execute(delete(Follow).where(((Follow.follower_id == me.id) & (Follow.following_id == user_id))
                                    | ((Follow.follower_id == user_id) & (Follow.following_id == me.id))))
    db.commit()
    return {"blocked": True}


@router.delete("/users/{user_id}/block")
def unblock(user_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    db.execute(delete(Block).where(Block.blocker_id == me.id, Block.blocked_id == user_id))
    db.commit()
    return {"blocked": False}


# ───────── Report ─────────
REASONS = "spam|harassment|nudity|violence|hate|scam|underage|self_harm|other"
TARGETS = {"user": User, "post": Post, "comment": Comment, "message": Message, "photo": DumpMedia}


class ReportIn(BaseModel):
    kind: str = Field(pattern="^(user|post|comment|message|photo)$")
    target_id: int
    reason: str = Field(pattern=f"^({REASONS})$")
    details: str = Field(default="", max_length=500)


@router.post("/reports", status_code=201)
def report(body: ReportIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    target = get_or_404(db, TARGETS[body.kind], body.target_id, "That")
    # Private things can only be reported by people who can see them.
    if body.kind == "message":
        require_member(db, target.squad_id, me)
    if body.kind == "photo":
        require_member(db, db.get(Plan, target.plan_id).squad_id, me)
    already = db.scalar(select(Report.id).where(Report.reporter_id == me.id, Report.kind == body.kind,
                                                Report.target_id == body.target_id, Report.status == "open"))
    if not already:
        db.add(Report(reporter_id=me.id, kind=body.kind, target_id=body.target_id, reason=body.reason,
                      details=body.details.strip()))
        db.commit()
    return {"reported": True}


# ───────── Two-step login ─────────
class PasswordIn(BaseModel):
    password: str


class CodeIn(BaseModel):
    code: str = Field(max_length=20)


@router.post("/auth/2fa/setup")
def setup_2fa(body: PasswordIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Step 1: get a secret to add to an authenticator app. Nothing changes until step 2."""
    confirm_password(me, body.password)
    x = extra(db, me.id)
    if x.totp_on:
        raise HTTPException(409, "Two-step login is already on")
    x.totp_secret, x.totp_last_step = totp.new_secret(), 0
    db.commit()
    return {"secret": x.totp_secret,
            "uri": f"otpauth://totp/LinkUp:{quote(me.username)}?secret={x.totp_secret}&issuer=LinkUp"}


@router.post("/auth/2fa/enable")
def enable_2fa(body: CodeIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Step 2: prove the authenticator app works. Returns one-time recovery codes."""
    x = extra(db, me.id)
    if x.totp_on or not x.totp_secret:
        raise HTTPException(409, "Start the setup again")
    x.recovery_codes = "[]"
    if not totp.check(x, body.code):
        raise HTTPException(422, "That code isn't right. Check your phone's clock and try the next one.")
    x.totp_on = True
    codes = totp.new_recovery_codes(x)
    db.commit()
    return {"enabled": True, "recovery_codes": codes}


@router.post("/auth/2fa/disable")
def disable_2fa(body: PasswordIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    confirm_password(me, body.password)
    x = extra(db, me.id)
    x.totp_on, x.totp_secret, x.recovery_codes = False, None, "[]"
    db.commit()
    return {"enabled": False}


# ───────── Live location ─────────
FRESH = timedelta(minutes=10)


def sharing_open(p: Plan) -> bool:
    """Only around the plan itself: from 2 hours before it starts until 12 hours after."""
    return bool(p.starts_at and p.starts_at - timedelta(hours=2) <= utcnow() <= p.starts_at + timedelta(hours=12))


class SpotIn(BaseModel):
    lat: float = Field(ge=-90, le=90)
    lon: float = Field(ge=-180, le=180)


def _plan(db: Session, plan_id: int, me: User) -> Plan:
    p = get_or_404(db, Plan, plan_id, "Plan")
    require_member(db, p.squad_id, me)
    return p


@router.get("/plans/{plan_id}/locations")
def locations(plan_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = _plan(db, plan_id, me)
    if not sharing_open(p):
        return {"open": False, "people": []}
    allowed = set(member_ids(db, p.squad_id)) - hidden_from(db, me.id)
    rows = db.scalars(select(LiveLocation).where(LiveLocation.plan_id == p.id,
                                                 LiveLocation.updated_at > utcnow() - FRESH))
    return {"open": True, "people": [{"user": user_brief(db.get(User, r.user_id)), "lat": r.lat, "lon": r.lon,
                                      "updated_at": iso(r.updated_at)} for r in rows if r.user_id in allowed]}


def _tell_squad(db: Session, p: Plan):
    # Only "something changed" is sent; each app then asks for what it's allowed to see.
    hub.publish(member_ids(db, p.squad_id), {"type": "location_updated", "plan_id": p.id})


@router.put("/plans/{plan_id}/location")
def share_location(plan_id: int, body: SpotIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = _plan(db, plan_id, me)
    if not sharing_open(p):
        raise HTTPException(409, "You can share your location from 2 hours before the plan until 12 hours after")
    row = db.scalar(select(LiveLocation).where(LiveLocation.plan_id == p.id, LiveLocation.user_id == me.id))
    if row:
        row.lat, row.lon, row.updated_at = body.lat, body.lon, utcnow()
    else:
        db.add(LiveLocation(plan_id=p.id, user_id=me.id, lat=body.lat, lon=body.lon))
    db.commit()
    _tell_squad(db, p)
    return {"sharing": True}


@router.delete("/plans/{plan_id}/location")
def stop_location(plan_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Stopping deletes the position from the server. No history is kept."""
    p = get_or_404(db, Plan, plan_id, "Plan")
    db.execute(delete(LiveLocation).where(LiveLocation.plan_id == p.id, LiveLocation.user_id == me.id))
    db.commit()
    _tell_squad(db, p)
    return {"sharing": False}
