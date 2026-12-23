"""Squads (friend groups): create, join with an invite code, members, roles."""
import secrets

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from ..common import get_or_404, has_plus, iso, member_ids, membership, notify, require_member, user_brief
from ..config import FREE_SQUAD_SIZE, PLUS_SQUAD_SIZE
from ..database import get_db
from ..models import Membership, Message, Plan, Squad, SquadExtra, User
from ..realtime import hub
from ..security import current_user

router = APIRouter(prefix="/squads", tags=["squads"])
CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # no 0/O or 1/I — easy to read out loud


def new_code(db: Session) -> str:
    while True:
        code = "".join(secrets.choice(CODE_CHARS) for _ in range(6))
        if not db.scalar(select(Squad.id).where(Squad.invite_code == code)):
            return code


def squad_json(db: Session, s: Squad, me: User) -> dict:
    mine = next((m for m in s.members if m.user_id == me.id), None)
    last = db.scalar(select(Message).where(Message.squad_id == s.id).order_by(Message.id.desc()).limit(1))
    unread = db.scalar(select(func.count()).select_from(Message).where(
        Message.squad_id == s.id, Message.id > (mine.last_read_id if mine else 0), Message.user_id != me.id))
    ids = [m.user_id for m in s.members]
    return {
        "id": s.id, "name": s.name, "emoji": s.emoji, "invite_code": s.invite_code,
        "color": (db.get(SquadExtra, s.id) or SquadExtra(color="blue")).color,
        "members": [{**user_brief(m.user), "role": m.role} for m in s.members],
        "online": hub.online(ids),
        "my_role": mine.role if mine else None, "muted": mine.muted if mine else False,
        "plan_count": db.scalar(select(func.count()).select_from(Plan).where(Plan.squad_id == s.id)),
        "last_message": {"text": last.text or "📷 Photo", "by": last.user.name, "at": iso(last.created_at)} if last else None,
        "unread": unread,
    }


class SquadIn(BaseModel):
    name: str = Field(min_length=1, max_length=60)
    emoji: str = Field(default="🔥", max_length=8)


class JoinIn(BaseModel):
    code: str


class SquadUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=60)
    emoji: str | None = Field(default=None, max_length=8)
    muted: bool | None = None
    color: str | None = Field(default=None, pattern="^(blue|violet|sunset|mint|rose)$")


@router.post("", status_code=201)
def create(body: SquadIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    s = Squad(name=body.name.strip(), emoji=body.emoji.strip() or "🔥", invite_code=new_code(db))
    s.members.append(Membership(user_id=me.id, role="admin"))
    db.add(s)
    db.commit()
    return squad_json(db, s, me)


@router.get("")
def my_squads(me: User = Depends(current_user), db: Session = Depends(get_db)):
    rows = db.scalars(select(Squad).join(Membership).where(Membership.user_id == me.id).order_by(Squad.id.desc()))
    out = [squad_json(db, s, me) for s in rows]
    out.sort(key=lambda s: (s["last_message"] or {}).get("at") or "", reverse=True)  # most recent chat first
    return out


@router.post("/join")
def join(body: JoinIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    s = db.scalar(select(Squad).where(Squad.invite_code == body.code.strip().upper()))
    if not s:
        raise HTTPException(404, "No squad with that code")
    if not membership(db, s.id, me.id):
        limit = PLUS_SQUAD_SIZE if any(has_plus(db, m.user_id) for m in s.members if m.role == "admin") else FREE_SQUAD_SIZE
        if len(s.members) >= limit:
            raise HTTPException(409, f"This squad is full ({limit} people)")
        others = member_ids(db, s.id, skip_muted=True)
        s.members.append(Membership(user_id=me.id))
        db.commit()
        notify(db, others, "squad_join", f"{me.name} joined {s.name} {s.emoji}", "",
               {"screen": "squad", "squad_id": s.id})
    return squad_json(db, s, me)


@router.get("/{squad_id}")
def get_squad(squad_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, squad_id, me)
    return squad_json(db, db.get(Squad, squad_id), me)


@router.patch("/{squad_id}")
def update(squad_id: int, body: SquadUpdate, me: User = Depends(current_user), db: Session = Depends(get_db)):
    m = require_member(db, squad_id, me)
    s = db.get(Squad, squad_id)
    if (body.name is not None or body.emoji is not None or body.color is not None) and m.role != "admin":
        raise HTTPException(403, "Only admins can change the squad")
    if body.name is not None:
        s.name = body.name.strip()
    if body.emoji is not None:
        s.emoji = body.emoji.strip() or s.emoji
    if body.color is not None:
        x = db.get(SquadExtra, squad_id)
        if x:
            x.color = body.color
        else:
            db.add(SquadExtra(squad_id=squad_id, color=body.color))
    if body.muted is not None:
        m.muted = body.muted
    db.commit()
    return squad_json(db, s, me)


@router.post("/{squad_id}/rotate-code")
def rotate_code(squad_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    """If an invite code leaks, an admin can make a new one."""
    if require_member(db, squad_id, me).role != "admin":
        raise HTTPException(403, "Only admins can do that")
    s = db.get(Squad, squad_id)
    s.invite_code = new_code(db)
    db.commit()
    return squad_json(db, s, me)


@router.post("/{squad_id}/leave")
def leave(squad_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    m = require_member(db, squad_id, me)
    s = db.get(Squad, squad_id)
    db.delete(m)
    db.flush()
    remaining = [x for x in s.members if x.user_id != me.id]
    if not remaining:
        db.delete(s)  # last person out turns off the lights
    elif m.role == "admin" and not any(x.role == "admin" for x in remaining):
        remaining[0].role = "admin"  # never leave a squad without an admin
    db.commit()
    return {"left": True}


@router.delete("/{squad_id}/members/{user_id}")
def remove_member(squad_id: int, user_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    if require_member(db, squad_id, me).role != "admin":
        raise HTTPException(403, "Only admins can remove people")
    target = membership(db, squad_id, user_id)
    if not target:
        raise HTTPException(404, "Not a member")
    if target.user_id == me.id:
        raise HTTPException(400, "Use leave instead")
    db.delete(target)
    db.commit()
    return squad_json(db, get_or_404(db, Squad, squad_id, "Squad"), me)


@router.post("/{squad_id}/members/{user_id}/admin")
def make_admin(squad_id: int, user_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    if require_member(db, squad_id, me).role != "admin":
        raise HTTPException(403, "Only admins can do that")
    target = membership(db, squad_id, user_id)
    if not target:
        raise HTTPException(404, "Not a member")
    target.role = "admin"
    db.commit()
    return squad_json(db, db.get(Squad, squad_id), me)
