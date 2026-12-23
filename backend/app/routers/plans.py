"""Plans: polls (with deadline + auto-winner), RSVP, who's-bringing-what checklist."""
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from ..common import get_or_404, iso, member_ids, notify, require_member, user_brief
from ..database import get_db
from ..models import ChecklistItem, DumpMedia, Expense, Membership, Plan, PlanExtra, PollOption, Rsvp, User, Vote, utcnow
from ..realtime import hub
from ..security import current_user

router = APIRouter(tags=["plans"])


def winner(plan: Plan) -> dict | None:
    """When the poll has closed, the option with most votes wins (first one on a tie)."""
    if not plan.options or not plan.poll_closes_at or plan.poll_closes_at > utcnow():
        return None
    best = max(plan.options, key=lambda o: len(o.votes))
    return {"id": best.id, "label": best.label} if best.votes else None


def plan_json(db: Session, p: Plan, me: User) -> dict:
    rsvps = {"in": [], "maybe": [], "out": []}
    for r in p.rsvps:
        rsvps[r.status].append(r.user_id)
    users = {u.id: u for u in db.scalars(select(User).where(User.id.in_(
        [r.user_id for r in p.rsvps] + [c.claimed_by for c in p.checklist if c.claimed_by] + [p.created_by])))}
    closed = bool(p.poll_closes_at and p.poll_closes_at <= utcnow())
    return {
        "id": p.id, "squad": {"id": p.squad.id, "name": p.squad.name, "emoji": p.squad.emoji},
        "title": p.title, "description": p.description, "location": p.location,
        "starts_at": iso(p.starts_at), "created_by": user_brief(users.get(p.created_by)), "created_at": iso(p.created_at),
        "repeat_weekly": bool((x := db.get(PlanExtra, p.id)) and x.repeat_weekly),
        "poll": {
            "question": p.poll_question or "Vote", "closes_at": iso(p.poll_closes_at), "closed": closed,
            "winner": winner(p),
            "options": [{"id": o.id, "label": o.label, "votes": len(o.votes),
                         "voted": any(v.user_id == me.id for v in o.votes),
                         "voters": [v.user_id for v in o.votes]} for o in p.options],
        },
        "rsvps": rsvps, "my_rsvp": next((r.status for r in p.rsvps if r.user_id == me.id), None),
        "people": {uid: user_brief(u) for uid, u in users.items()},
        "checklist": [{"id": c.id, "text": c.text, "done": c.done,
                       "claimed_by": user_brief(users.get(c.claimed_by)) if c.claimed_by else None}
                      for c in p.checklist],
        "photo_count": db.scalar(select(func.count()).select_from(DumpMedia).where(DumpMedia.plan_id == p.id)),
        "spent_paise": db.scalar(select(func.coalesce(func.sum(Expense.amount_paise), 0)).where(Expense.plan_id == p.id)),
    }


def load_plan(db: Session, plan_id: int, me: User) -> Plan:
    p = get_or_404(db, Plan, plan_id, "Plan")
    require_member(db, p.squad_id, me)
    return p


def broadcast(db: Session, p: Plan):
    """Tell everyone in the squad the plan changed, so open screens refresh live."""
    hub.publish(member_ids(db, p.squad_id), {"type": "plan_updated", "plan_id": p.id, "squad_id": p.squad_id})


class PlanIn(BaseModel):
    title: str = Field(min_length=1, max_length=80)
    description: str = Field(default="", max_length=1000)
    location: str = Field(default="", max_length=200)
    starts_at: datetime | None = None
    poll_question: str = Field(default="", max_length=120)
    options: list[str] = Field(default_factory=list, max_length=10)
    poll_closes_at: datetime | None = None
    checklist: list[str] = Field(default_factory=list, max_length=30)
    repeat_weekly: bool = False


class PlanUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=1, max_length=80)
    description: str | None = Field(default=None, max_length=1000)
    location: str | None = Field(default=None, max_length=200)
    starts_at: datetime | None = None
    clear_starts_at: bool = False
    stop_repeating: bool = False


def naive_utc(dt: datetime | None) -> datetime | None:
    """The app sends times with a timezone (e.g. +05:30). We store everything in UTC."""
    if dt and dt.tzinfo:
        return dt.astimezone(timezone.utc).replace(tzinfo=None)
    return dt


@router.post("/squads/{squad_id}/plans", status_code=201)
def create_plan(squad_id: int, body: PlanIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, squad_id, me)
    if body.repeat_weekly and not body.starts_at:
        raise HTTPException(422, "Pick a date and time for a weekly plan")
    p = Plan(squad_id=squad_id, title=body.title.strip(), description=body.description.strip(),
             location=body.location.strip(), starts_at=naive_utc(body.starts_at),
             poll_question=body.poll_question.strip(), poll_closes_at=naive_utc(body.poll_closes_at), created_by=me.id)
    for label in dict.fromkeys(o.strip()[:60] for o in body.options if o.strip()):
        p.options.append(PollOption(label=label))
    for text in body.checklist:
        if text.strip():
            p.checklist.append(ChecklistItem(text=text.strip()[:100]))
    p.rsvps.append(Rsvp(user_id=me.id, status="in"))  # whoever makes the plan is in
    db.add(p)
    db.flush()
    if body.repeat_weekly:
        db.add(PlanExtra(plan_id=p.id, repeat_weekly=True))
    db.commit()
    s = p.squad
    notify(db, member_ids(db, squad_id, skip_muted=True), "plan_new", f"New plan in {s.name} {s.emoji}",
           f"{me.name}: {p.title}", {"screen": "plan", "plan_id": p.id}, exclude=me.id)
    return plan_json(db, p, me)


@router.get("/squads/{squad_id}/plans")
def list_plans(squad_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, squad_id, me)
    rows = list(db.scalars(select(Plan).where(Plan.squad_id == squad_id).order_by(Plan.id.desc())))
    # Coming up first (soonest on top), then plans without a date yet, then past ones (newest first).
    recent = utcnow() - timedelta(hours=6)  # a plan stays on top while it's happening
    coming = sorted((p for p in rows if p.starts_at and p.starts_at >= recent), key=lambda p: p.starts_at)
    undated = [p for p in rows if not p.starts_at]
    past = sorted((p for p in rows if p.starts_at and p.starts_at < recent), key=lambda p: p.starts_at, reverse=True)
    return [plan_json(db, p, me) for p in coming + undated + past]


@router.get("/plans/upcoming")
def upcoming(me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Plans across all your squads that haven't happened yet (for the home screen)."""
    mine = select(Membership.squad_id).where(Membership.user_id == me.id)
    rows = db.scalars(select(Plan).where(Plan.squad_id.in_(mine), or_(Plan.starts_at.is_(None), Plan.starts_at >= utcnow()))
                      .order_by(Plan.starts_at.is_(None), Plan.starts_at, Plan.id.desc()).limit(20))
    return [plan_json(db, p, me) for p in rows]


@router.get("/plans/{plan_id}")
def get_plan(plan_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    return plan_json(db, load_plan(db, plan_id, me), me)


@router.patch("/plans/{plan_id}")
def update_plan(plan_id: int, body: PlanUpdate, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = load_plan(db, plan_id, me)
    for field in ("title", "description", "location"):
        val = getattr(body, field)
        if val is not None:
            setattr(p, field, val.strip())
    if body.starts_at is not None:
        p.starts_at, p.reminded = naive_utc(body.starts_at), False
    if body.clear_starts_at:
        p.starts_at = None
    if body.stop_repeating and (x := db.get(PlanExtra, p.id)):
        x.repeat_weekly = False
    db.commit()
    broadcast(db, p)
    return plan_json(db, p, me)


@router.delete("/plans/{plan_id}")
def delete_plan(plan_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = load_plan(db, plan_id, me)
    m = require_member(db, p.squad_id, me)
    if p.created_by != me.id and m.role != "admin":
        raise HTTPException(403, "Only the creator or an admin can delete this plan")
    db.delete(p)
    db.commit()
    return {"deleted": True}


@router.post("/plans/{plan_id}/options/{option_id}/vote")
def toggle_vote(plan_id: int, option_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = load_plan(db, plan_id, me)
    if p.poll_closes_at and p.poll_closes_at <= utcnow():
        raise HTTPException(409, "Voting has closed")
    option = next((o for o in p.options if o.id == option_id), None)
    if not option:
        raise HTTPException(404, "Option not found")
    mine = next((v for v in option.votes if v.user_id == me.id), None)
    if mine:
        option.votes.remove(mine)
    else:
        option.votes.append(Vote(user_id=me.id))
    db.commit()
    broadcast(db, p)
    return plan_json(db, p, me)


class OptionIn(BaseModel):
    label: str = Field(min_length=1, max_length=60)


@router.post("/plans/{plan_id}/options", status_code=201)
def add_option(plan_id: int, body: OptionIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = load_plan(db, plan_id, me)
    if len(p.options) >= 10:
        raise HTTPException(422, "Max 10 options")
    p.options.append(PollOption(label=body.label.strip()))
    db.commit()
    broadcast(db, p)
    return plan_json(db, p, me)


class RsvpIn(BaseModel):
    status: str = Field(pattern="^(in|maybe|out)$")


@router.put("/plans/{plan_id}/rsvp")
def rsvp(plan_id: int, body: RsvpIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = load_plan(db, plan_id, me)
    r = next((r for r in p.rsvps if r.user_id == me.id), None)
    if r:
        r.status = body.status
    else:
        p.rsvps.append(Rsvp(user_id=me.id, status=body.status))
    db.commit()
    broadcast(db, p)
    return plan_json(db, p, me)


class ItemIn(BaseModel):
    text: str = Field(min_length=1, max_length=100)


class ItemUpdate(BaseModel):
    claim: bool | None = None
    done: bool | None = None


@router.post("/plans/{plan_id}/checklist", status_code=201)
def add_item(plan_id: int, body: ItemIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = load_plan(db, plan_id, me)
    p.checklist.append(ChecklistItem(text=body.text.strip()))
    db.commit()
    broadcast(db, p)
    return plan_json(db, p, me)


@router.patch("/checklist/{item_id}")
def update_item(item_id: int, body: ItemUpdate, me: User = Depends(current_user), db: Session = Depends(get_db)):
    item = get_or_404(db, ChecklistItem, item_id, "Item")
    p = load_plan(db, item.plan_id, me)
    if body.claim is not None:
        if body.claim:
            item.claimed_by = me.id
        elif item.claimed_by == me.id:
            item.claimed_by = None
    if body.done is not None:
        item.done = body.done
    db.commit()
    broadcast(db, p)
    return plan_json(db, p, me)


@router.delete("/checklist/{item_id}")
def delete_item(item_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    item = get_or_404(db, ChecklistItem, item_id, "Item")
    p = load_plan(db, item.plan_id, me)
    db.delete(item)
    db.commit()
    broadcast(db, p)
    return plan_json(db, p, me)


@router.post("/plans/{plan_id}/nudge")
def nudge(plan_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Poke everyone who hasn't voted or RSVP'd yet."""
    p = load_plan(db, plan_id, me)
    voted = {v.user_id for o in p.options for v in o.votes} | {r.user_id for r in p.rsvps}
    lazy = [u for u in member_ids(db, p.squad_id) if u not in voted]
    notify(db, lazy, "nudge", f"{me.name} is waiting on you 👀", f"Vote / RSVP for {p.title}",
           {"screen": "plan", "plan_id": p.id}, exclude=me.id)
    return {"nudged": len([u for u in lazy if u != me.id])}
