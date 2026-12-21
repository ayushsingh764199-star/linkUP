"""Small helpers shared by every router: turning rows into JSON, permission
checks, and sending notifications."""
import json
from datetime import datetime

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.orm import Session

from .models import Membership, Notification, Squad, User
from .realtime import hub
from .storage import url


def iso(dt: datetime | None) -> str | None:
    return dt.isoformat() + "Z" if dt else None


def user_brief(u: User | None) -> dict | None:
    if not u:
        return None
    return {"id": u.id, "username": u.username, "name": u.name, "avatar": url(u.avatar)}


def get_or_404(db: Session, model, obj_id: int, what: str):
    obj = db.get(model, obj_id)
    if not obj:
        raise HTTPException(404, f"{what} not found")
    return obj


def membership(db: Session, squad_id: int, user_id: int) -> Membership | None:
    return db.scalar(select(Membership).where(Membership.squad_id == squad_id, Membership.user_id == user_id))


def require_member(db: Session, squad_id: int, me: User) -> Membership:
    """Only squad members may see or change anything inside a squad."""
    get_or_404(db, Squad, squad_id, "Squad")
    m = membership(db, squad_id, me.id)
    if not m:
        raise HTTPException(403, "You're not in this squad")
    return m


def member_ids(db: Session, squad_id: int, skip_muted: bool = False) -> list[int]:
    q = select(Membership.user_id).where(Membership.squad_id == squad_id)
    if skip_muted:
        q = q.where(Membership.muted.is_(False))
    return list(db.scalars(q))


def notification_json(n: Notification) -> dict:
    return {"id": n.id, "kind": n.kind, "title": n.title, "body": n.body,
            "data": json.loads(n.data or "{}"), "read": n.read, "created_at": iso(n.created_at)}


def notify(db: Session, user_ids, kind: str, title: str, body: str = "", data: dict | None = None,
           exclude: int | None = None) -> None:
    """Save a notification for each user and push it live to anyone online.
    (Step 11 adds real phone push notifications through Firebase.)"""
    targets = {u for u in user_ids if u != exclude}
    rows = [Notification(user_id=u, kind=kind, title=title[:120], body=body[:300],
                         data=json.dumps(data or {})) for u in targets]
    if not rows:
        return
    db.add_all(rows)
    db.commit()
    for n in rows:
        hub.publish([n.user_id], {"type": "notification", "notification": notification_json(n)})
