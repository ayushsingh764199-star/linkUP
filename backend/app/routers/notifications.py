"""Notifications inbox + the background reminder loop."""
import asyncio
from datetime import timedelta

from fastapi import APIRouter, Depends
from sqlalchemy import func, select, update
from sqlalchemy.orm import Session

from ..common import get_or_404, member_ids, notification_json, notify
from ..database import SessionLocal, get_db
from ..models import Notification, Plan, Rsvp, User, utcnow
from ..security import current_user

router = APIRouter(prefix="/notifications", tags=["notifications"])


@router.get("")
def inbox(me: User = Depends(current_user), db: Session = Depends(get_db)):
    rows = db.scalars(select(Notification).where(Notification.user_id == me.id).order_by(Notification.id.desc()).limit(100))
    return [notification_json(n) for n in rows]


@router.get("/unread-count")
def unread(me: User = Depends(current_user), db: Session = Depends(get_db)):
    return {"count": db.scalar(select(func.count()).select_from(Notification)
                               .where(Notification.user_id == me.id, Notification.read.is_(False)))}


@router.post("/read-all")
def read_all(me: User = Depends(current_user), db: Session = Depends(get_db)):
    db.execute(update(Notification).where(Notification.user_id == me.id).values(read=True))
    db.commit()
    return {"ok": True}


@router.post("/{notification_id}/read")
def read_one(notification_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    n = get_or_404(db, Notification, notification_id, "Notification")
    if n.user_id == me.id:
        n.read = True
        db.commit()
    return notification_json(n)


def run_reminders_once(db: Session) -> int:
    """Send 'starts in 2h' and 'poll closes in 1h' reminders. Returns how many plans were reminded."""
    now, sent = utcnow(), 0
    for p in db.scalars(select(Plan).where(Plan.reminded.is_(False), Plan.starts_at.is_not(None),
                                           Plan.starts_at > now, Plan.starts_at <= now + timedelta(hours=2))):
        going = [r.user_id for r in db.scalars(select(Rsvp).where(Rsvp.plan_id == p.id, Rsvp.status != "out"))]
        p.reminded = True
        db.commit()
        notify(db, going, "reminder", f"⏰ {p.title} starts soon", p.location or p.squad.name,
               {"screen": "plan", "plan_id": p.id})
        sent += 1
    for p in db.scalars(select(Plan).where(Plan.poll_reminded.is_(False), Plan.poll_closes_at.is_not(None),
                                           Plan.poll_closes_at > now, Plan.poll_closes_at <= now + timedelta(hours=1))):
        voted = {v.user_id for o in p.options for v in o.votes}
        p.poll_reminded = True
        db.commit()
        notify(db, [u for u in member_ids(db, p.squad_id, skip_muted=True) if u not in voted], "poll_closing",
               f"🗳️ Voting for {p.title} closes in 1 hour", "Get your vote in", {"screen": "plan", "plan_id": p.id})
        sent += 1
    return sent


async def reminder_loop():
    """Runs forever in the background while the server is up. (In Step 9 this
    becomes a scheduled AWS Lambda — no server needs to stay awake for it.)"""
    while True:
        try:
            await asyncio.to_thread(_tick)
        except Exception as e:  # never let one bad row kill the loop
            print("reminder loop error:", e)
        await asyncio.sleep(60)


def _tick():
    with SessionLocal() as db:
        run_reminders_once(db)
