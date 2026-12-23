"""Notifications inbox + the background reminder loop."""
import asyncio
from datetime import datetime, timedelta

from fastapi import APIRouter, Depends
from pydantic import BaseModel
from sqlalchemy import delete, func, select, update
from sqlalchemy.orm import Session

from ..common import NOTIFY_GROUPS, extra, get_or_404, member_ids, notification_json, notify
from ..config import TZ_OFFSET_MIN
from ..database import SessionLocal, get_db
from ..models import (ChecklistItem, LiveLocation, Membership, Notification, Plan, PlanExtra, Rsvp, User,
                      utcnow)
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


class PrefsIn(BaseModel):
    muted: list[str]


@router.put("/prefs")
def set_prefs(body: PrefsIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Choose which kinds of notifications you don't want: social, chat, plans, money, summary."""
    extra(db, me.id).muted_kinds = ",".join(g for g in NOTIFY_GROUPS if g in body.muted)
    db.commit()
    return {"muted": [g for g in NOTIFY_GROUPS if g in body.muted]}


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


def repeat_weekly_once(db: Session) -> int:
    """A weekly plan that has started gets a copy for next week (new poll-free plan, same checklist)."""
    now, made = utcnow(), 0
    rows = db.execute(select(Plan, PlanExtra).join(PlanExtra, PlanExtra.plan_id == Plan.id).where(
        PlanExtra.repeat_weekly.is_(True), PlanExtra.repeated.is_(False), Plan.starts_at <= now)).all()
    for p, x in rows:
        starts = p.starts_at + timedelta(days=7)
        while starts <= now:  # the server was off for a while: skip to the next future week
            starts += timedelta(days=7)
        nxt = Plan(squad_id=p.squad_id, title=p.title, description=p.description, location=p.location,
                   starts_at=starts, created_by=p.created_by)
        nxt.checklist = [ChecklistItem(text=c.text) for c in p.checklist]
        db.add(nxt)
        db.flush()
        db.add(PlanExtra(plan_id=nxt.id, repeat_weekly=True))
        x.repeated = True
        db.commit()
        notify(db, member_ids(db, p.squad_id, skip_muted=True), "plan_new", f"🔁 {p.title} is on again next week",
               p.squad.name, {"screen": "plan", "plan_id": nxt.id})
        made += 1
    return made


def forget_old_locations(db: Session) -> int:
    n = db.execute(delete(LiveLocation).where(LiveLocation.updated_at < utcnow() - timedelta(minutes=30))).rowcount
    db.commit()
    return n


def weekly_summary_once(db: Session, now: datetime | None = None) -> int:
    """Sunday evening: 'You have 3 plans coming up this week'. Sent once per person per week."""
    now = now or utcnow()
    sent = 0
    for uid in db.scalars(select(Membership.user_id).distinct()).all():
        already = db.scalar(select(Notification.id).where(Notification.user_id == uid, Notification.kind == "weekly",
                                                          Notification.created_at > now - timedelta(days=6)))
        if already:
            continue
        mine = select(Membership.squad_id).where(Membership.user_id == uid)
        plans = list(db.scalars(select(Plan).where(Plan.squad_id.in_(mine), Plan.starts_at > now,
                                                   Plan.starts_at < now + timedelta(days=7)).order_by(Plan.starts_at)))
        if plans:
            notify(db, [uid], "weekly", f"📅 {len(plans)} plan{'s' if len(plans) > 1 else ''} this week",
                   ", ".join(p.title for p in plans[:4]), {"screen": "plan", "plan_id": plans[0].id})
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
        repeat_weekly_once(db)
        forget_old_locations(db)
        local = utcnow() + timedelta(minutes=TZ_OFFSET_MIN)
        if local.weekday() == 6 and local.hour == 18:  # Sunday 6 pm
            weekly_summary_once(db)
