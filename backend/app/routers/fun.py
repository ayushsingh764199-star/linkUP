"""8. Fun: streaks, badges, leaderboard, "most likely to…" polls, Wrapped, On this day."""
from collections import Counter
from datetime import date, datetime, timedelta

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from ..common import get_or_404, iso, member_ids, notify, require_member, user_brief
from ..config import TZ_OFFSET_MIN
from ..database import get_db
from ..models import (DumpMedia, Expense, FunPoll, FunVote, Membership, Message, Plan, Reaction, Squad, User,
                      utcnow)
from ..realtime import hub
from ..security import current_user
from ..storage import url

router = APIRouter(tags=["fun"])
LOCAL = timedelta(minutes=TZ_OFFSET_MIN)


def local_day(dt: datetime) -> date:
    return (dt + LOCAL).date()


def monday(d: date) -> date:
    return d - timedelta(days=d.weekday())


def hangouts(db: Session, squad_id: int) -> list[Plan]:
    """A hangout = a plan that has already started and that at least two people said "in" to."""
    rows = db.scalars(select(Plan).where(Plan.squad_id == squad_id, Plan.starts_at <= utcnow()).order_by(Plan.starts_at))
    return [p for p in rows if sum(r.status == "in" for r in p.rsvps) >= 2]


def streak(days: list[date], today: date) -> tuple[int, int]:
    """(current, longest) number of weeks in a row with a hangout.
    The current streak survives until a whole week passes without one."""
    weeks = sorted({monday(d) for d in days})
    longest = run = 0
    prev = None
    for w in weeks:
        run = run + 1 if prev and w - prev == timedelta(days=7) else 1
        longest, prev = max(longest, run), w
    alive = bool(weeks) and monday(today) - weeks[-1] <= timedelta(days=7)
    return (run if alive else 0), longest


def tally(db: Session, squad_id: int, since: datetime | None = None, until: datetime | None = None) -> dict:
    """Who did what in the squad (optionally between two moments)."""
    def between(col, q):
        if since:
            q = q.where(col >= since)
        return q.where(col < until) if until else q

    def per_user(user_col, when, q_filter):
        q = between(when, select(user_col, func.count()).where(q_filter)).group_by(user_col)
        return Counter(dict(db.execute(q).all()))

    plan_ids = select(Plan.id).where(Plan.squad_id == squad_id)
    met = [p for p in hangouts(db, squad_id)
           if (not since or p.starts_at >= since) and (not until or p.starts_at < until)]
    spent = Counter()
    for uid, paise in db.execute(between(Expense.created_at, select(Expense.paid_by, func.sum(Expense.amount_paise))
                                         .where(Expense.squad_id == squad_id)).group_by(Expense.paid_by)):
        spent[uid] = int(paise)
    return {
        "hangouts": met,
        "plans": per_user(Plan.created_by, Plan.created_at, Plan.squad_id == squad_id),
        "showed_up": Counter(r.user_id for p in met for r in p.rsvps if r.status == "in"),
        "photos": per_user(DumpMedia.uploader_id, DumpMedia.created_at, DumpMedia.plan_id.in_(plan_ids)),
        "messages": per_user(Message.user_id, Message.created_at, Message.squad_id == squad_id),
        "paid": spent,
    }


BADGES = [  # (counter, emoji, title, what it means)
    ("plans", "🗺️", "The Planner", "Made the most plans"),
    ("showed_up", "🤝", "Ride or Die", "Showed up the most"),
    ("photos", "📸", "Paparazzi", "Added the most photos"),
    ("messages", "💬", "Chatterbox", "Sent the most messages"),
    ("paid", "💸", "The Bank", "Paid for the most"),
]


def points(t: dict, uid: int) -> int:
    return (t["plans"][uid] * 10 + t["showed_up"][uid] * 5 + t["photos"][uid] * 2
            + min(t["messages"][uid], 100))  # chat is capped so nobody wins by spamming


@router.get("/squads/{squad_id}/fun")
def squad_fun(squad_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, squad_id, me)
    t = tally(db, squad_id)
    users = {u.id: u for u in db.scalars(select(User).where(User.id.in_(member_ids(db, squad_id))))}
    now, best = streak([local_day(p.starts_at) for p in t["hangouts"]], local_day(utcnow()))
    badges = []
    for key, emoji, title, why in BADGES:
        here = {u: n for u, n in t[key].items() if u in users and n > 0}
        if here:
            top = max(here, key=lambda u: (here[u], -u))
            badges.append({"emoji": emoji, "title": title, "why": why, "user": user_brief(users[top])})
    board = sorted(({"user": user_brief(u), "points": points(t, i)} for i, u in users.items()),
                   key=lambda r: (-r["points"], r["user"]["name"]))
    return {"streak": now, "longest_streak": best, "hangouts": len(t["hangouts"]), "badges": badges, "leaderboard": board}


# ───────── "Who's most likely to…" ─────────
def poll_json(db: Session, p: FunPoll, me: User) -> dict:
    counts = Counter(v.target_id for v in p.votes)
    mine = next((v.target_id for v in p.votes if v.user_id == me.id), None)
    ids = set(member_ids(db, p.squad_id)) | set(counts)
    people = db.scalars(select(User).where(User.id.in_(ids)).order_by(User.name))
    # Results stay hidden until you vote, so nobody just copies the leader.
    return {"id": p.id, "question": p.question, "created_at": iso(p.created_at), "total": len(p.votes), "my_vote": mine,
            "can_delete": p.created_by == me.id,
            "people": [{**user_brief(u), "votes": counts[u.id] if mine else None} for u in people]}


class FunPollIn(BaseModel):
    question: str = Field(min_length=3, max_length=140)


class FunVoteIn(BaseModel):
    user_id: int


@router.get("/squads/{squad_id}/fun-polls")
def fun_polls(squad_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, squad_id, me)
    rows = db.scalars(select(FunPoll).where(FunPoll.squad_id == squad_id).order_by(FunPoll.id.desc()).limit(30))
    return [poll_json(db, p, me) for p in rows]


@router.post("/squads/{squad_id}/fun-polls", status_code=201)
def new_fun_poll(squad_id: int, body: FunPollIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, squad_id, me)
    p = FunPoll(squad_id=squad_id, question=body.question.strip(), created_by=me.id)
    db.add(p)
    db.commit()
    notify(db, member_ids(db, squad_id, skip_muted=True), "fun_poll", f"{me.name} asks 👀", p.question,
           {"screen": "squad", "squad_id": squad_id, "tab": 3}, exclude=me.id)
    return poll_json(db, p, me)


@router.post("/fun-polls/{poll_id}/vote")
def fun_vote(poll_id: int, body: FunVoteIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = get_or_404(db, FunPoll, poll_id, "Poll")
    require_member(db, p.squad_id, me)
    if body.user_id not in member_ids(db, p.squad_id):
        raise HTTPException(422, "Vote for someone in the squad")
    mine = next((v for v in p.votes if v.user_id == me.id), None)
    if mine:
        mine.target_id = body.user_id
    else:
        p.votes.append(FunVote(user_id=me.id, target_id=body.user_id))
    db.commit()
    hub.publish(member_ids(db, p.squad_id), {"type": "fun_updated", "squad_id": p.squad_id})
    return poll_json(db, p, me)


@router.delete("/fun-polls/{poll_id}")
def delete_fun_poll(poll_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = get_or_404(db, FunPoll, poll_id, "Poll")
    m = require_member(db, p.squad_id, me)
    if p.created_by != me.id and m.role != "admin":
        raise HTTPException(403, "Only who asked it or an admin can delete it")
    db.delete(p)
    db.commit()
    return {"deleted": True}


# ───────── Squad Wrapped ─────────
@router.get("/squads/{squad_id}/wrapped")
def wrapped(squad_id: int, year: int | None = None, me: User = Depends(current_user), db: Session = Depends(get_db)):
    """The squad's year in numbers (years start at local midnight, not UTC)."""
    require_member(db, squad_id, me)
    year = year or local_day(utcnow()).year
    if not 2000 <= year <= 2100:
        raise HTTPException(422, "Pick a real year")
    since, until = datetime(year, 1, 1) - LOCAL, datetime(year + 1, 1, 1) - LOCAL
    t = tally(db, squad_id, since, until)
    s = db.get(Squad, squad_id)
    users = {u.id: u for u in db.scalars(select(User).where(User.id.in_(member_ids(db, squad_id))))}

    def star(key):
        here = {u: n for u, n in t[key].items() if u in users and n > 0}
        if not here:
            return None
        top = max(here, key=lambda u: (here[u], -u))
        return {"user": user_brief(users[top]), "count": here[top]}

    days = [local_day(p.starts_at) for p in t["hangouts"]]
    months = Counter(d.month for d in days)
    emoji = db.execute(select(Reaction.emoji, func.count()).join(Message, Message.id == Reaction.message_id)
                       .where(Message.squad_id == squad_id, Message.created_at >= since, Message.created_at < until)
                       .group_by(Reaction.emoji).order_by(func.count().desc()).limit(1)).first()
    photos = db.scalars(select(DumpMedia).join(Plan, Plan.id == DumpMedia.plan_id)
                        .where(Plan.squad_id == squad_id, DumpMedia.created_at >= since, DumpMedia.created_at < until,
                               DumpMedia.kind == "photo").order_by(func.random()).limit(6))
    return {
        "year": year, "squad": {"id": s.id, "name": s.name, "emoji": s.emoji}, "members": len(users),
        "hangouts": len(days), "photos": sum(t["photos"].values()), "messages": sum(t["messages"].values()),
        "spent_paise": sum(t["paid"].values()), "longest_streak": streak(days, local_day(utcnow()))[1],
        "busiest_month": max(months, key=lambda m: (months[m], -m)) if months else None,
        "top_emoji": emoji[0] if emoji else None,
        "top_planner": star("plans"), "top_showed_up": star("showed_up"),
        "top_photos": star("photos"), "top_chat": star("messages"),
        "pictures": [url(m.thumb) for m in photos],
    }


# ───────── On this day ─────────
@router.get("/memories")
def memories(me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Your squads' plans from this date in earlier years that have photos."""
    today = local_day(utcnow())
    mine = select(Membership.squad_id).where(Membership.user_id == me.id)
    out = []
    for p in db.scalars(select(Plan).where(Plan.squad_id.in_(mine), Plan.starts_at < utcnow() - timedelta(days=300))):
        d = local_day(p.starts_at)
        if (d.month, d.day) != (today.month, today.day) or d.year == today.year:
            continue
        pics = list(db.scalars(select(DumpMedia).where(DumpMedia.plan_id == p.id, DumpMedia.kind == "photo").limit(4)))
        if pics:
            out.append({"plan_id": p.id, "title": p.title, "years": today.year - d.year,
                        "squad": f"{p.squad.emoji} {p.squad.name}", "pictures": [url(m.thumb) for m in pics]})
    return sorted(out, key=lambda m: m["years"])
