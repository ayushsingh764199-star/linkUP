"""11. The owner's side: reports, users, usage numbers, flags, deals, feedback, errors.
The page itself is app/admin.html, opened at /admin. Every endpoint checks you're an admin."""
from datetime import timedelta
from pathlib import Path

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from ..common import billing_on, extra, get_or_404, iso, user_brief
from ..database import get_db
from ..models import (Comment, DailyActive, Deal, DumpMedia, ErrorLog, Expense, FeatureFlag, Feedback, FunPoll, Message,
                      Payment, Plan, Post, Report, Squad, User, UserExtra, utcnow)
from ..realtime import hub
from ..security import admin_user
from ..storage import delete_files, url
from .discover import deal_json
from .platform import FLAGS, flag_percents

page = APIRouter(include_in_schema=False)
router = APIRouter(prefix="/admin/api", tags=["admin"], dependencies=[Depends(admin_user)])


@page.get("/admin")
def admin_page():
    return FileResponse(Path(__file__).resolve().parent.parent / "admin.html",
                        headers={"Content-Security-Policy": "default-src 'self' 'unsafe-inline'; img-src 'self' data:; "
                                                            "frame-ancestors 'none'"})


@router.get("/stats")
def stats(db: Session = Depends(get_db)):
    def count(model, *where):
        return db.scalar(select(func.count()).select_from(model).where(*where))
    week, today = utcnow() - timedelta(days=7), utcnow().date()
    active = dict(db.execute(select(DailyActive.day, func.count()).group_by(DailyActive.day)).all())
    return {
        "users": count(User, User.password_hash != "!"), "new_users_7d": count(User, User.created_at > week),
        "squads": count(Squad), "open_reports": count(Report, Report.status == "open"),
        "daily": [{"day": d, "active": active.get(d, 0)}
                  for d in ((today - timedelta(days=i)).isoformat() for i in range(13, -1, -1))],
        "used_7d": {"Messages": count(Message, Message.created_at > week), "Plans": count(Plan, Plan.created_at > week),
                    "Expenses": count(Expense, Expense.created_at > week), "Photos": count(DumpMedia, DumpMedia.created_at > week),
                    "Posts": count(Post, Post.created_at > week), "Fun polls": count(FunPoll, FunPoll.created_at > week)},
        "billing_on": billing_on(),
        "income_paise": db.scalar(select(func.coalesce(func.sum(Payment.amount_paise), 0)).where(Payment.status == "paid")),
    }


# ───────── Reports ─────────
def _content(db: Session, r: Report) -> dict:
    """What was reported, so you can judge it. Private messages open up only when reported."""
    if r.kind == "user":
        u = db.get(User, r.target_id)
        return {"owner": u, "text": u.bio if u else "", "image": url(u.avatar) if u else None}
    obj = db.get({"post": Post, "comment": Comment, "message": Message, "photo": DumpMedia}[r.kind], r.target_id)
    if not obj:
        return {"owner": None, "text": "(already deleted)", "image": None}
    if r.kind == "post":
        return {"owner": obj.author, "text": obj.caption, "image": url(obj.media[0].thumb) if obj.media else None}
    if r.kind == "photo":
        return {"owner": obj.uploader, "text": "", "image": url(obj.thumb)}
    return {"owner": obj.user, "text": obj.text, "image": url(obj.image) if r.kind == "message" else None}


@router.get("/reports")
def reports(status: str = "open", db: Session = Depends(get_db)):
    out = []
    for r in db.scalars(select(Report).where(Report.status == status).order_by(Report.id.desc()).limit(100)):
        c = _content(db, r)
        out.append({"id": r.id, "kind": r.kind, "reason": r.reason, "details": r.details, "created_at": iso(r.created_at),
                    "reporter": user_brief(db.get(User, r.reporter_id)), "owner": user_brief(c["owner"]),
                    "text": c["text"], "image": c["image"]})
    return out


class ResolveIn(BaseModel):
    action: str = Field(pattern="^(dismiss|remove)$")


@router.post("/reports/{report_id}")
def resolve(report_id: int, body: ResolveIn, db: Session = Depends(get_db)):
    r = get_or_404(db, Report, report_id, "Report")
    files = []
    if body.action == "remove":
        if r.kind == "user":
            raise HTTPException(422, "Suspend the user instead")
        obj = db.get({"post": Post, "comment": Comment, "message": Message, "photo": DumpMedia}[r.kind], r.target_id)
        if obj and r.kind == "message":
            files, obj.text, obj.image = [obj.image], "Removed by LinkUp", None
        elif obj:
            files = ([x for m in obj.media for x in (m.path, m.thumb)] if r.kind == "post"
                     else [obj.path, obj.thumb] if r.kind == "photo" else [])
            db.delete(obj)
    done = "removed" if body.action == "remove" else "dismissed"
    # Everyone who reported the same thing gets the same answer.
    for same in db.scalars(select(Report).where(Report.kind == r.kind, Report.target_id == r.target_id, Report.status == "open")):
        same.status = done
    db.commit()
    delete_files(*files)
    return {"status": done}


# ───────── Users ─────────
@router.get("/users")
def users(q: str = "", db: Session = Depends(get_db)):
    like = f"%{q.strip().lower()}%"
    rows = db.scalars(select(User).where(or_(User.username.like(like), func.lower(User.name).like(like),
                                             func.lower(User.email).like(like))).order_by(User.id.desc()).limit(50))
    out = []
    for u in rows:
        x = db.get(UserExtra, u.id)
        out.append({**user_brief(u), "email": u.email, "created_at": iso(u.created_at),
                    "banned": bool(x and x.banned), "is_admin": bool(x and x.is_admin)})
    return out


class BanIn(BaseModel):
    banned: bool


@router.post("/users/{user_id}/ban")
def ban(user_id: int, body: BanIn, me: User = Depends(admin_user), db: Session = Depends(get_db)):
    get_or_404(db, User, user_id, "User")
    x = extra(db, user_id)
    if user_id == me.id or x.is_admin:
        raise HTTPException(422, "Admins can't be suspended")
    x.banned = body.banned
    db.commit()
    if body.banned:
        hub.kick(user_id)  # closes their open chat connection right away
    return {"banned": x.banned}


# ───────── Feature flags ─────────
class FlagIn(BaseModel):
    percent: int = Field(ge=0, le=100)


@router.get("/flags")
def flags(db: Session = Depends(get_db)):
    return flag_percents(db)


@router.put("/flags/{name}")
def set_flag(name: str, body: FlagIn, db: Session = Depends(get_db)):
    if name not in FLAGS:
        raise HTTPException(404, "No such feature")
    f = db.get(FeatureFlag, name)
    if f:
        f.percent = body.percent
    else:
        db.add(FeatureFlag(name=name, percent=body.percent))
    db.commit()
    return flag_percents(db)


# ───────── Deals ─────────
class DealIn(BaseModel):
    title: str = Field(min_length=3, max_length=80)
    place: str = Field(default="", max_length=120)
    details: str = Field(default="", max_length=300)
    link: str = Field(default="", max_length=300, pattern=r"^(https?://.*)?$")


@router.get("/deals")
def all_deals(db: Session = Depends(get_db)):
    return [deal_json(d) for d in db.scalars(select(Deal).order_by(Deal.id.desc()))]


@router.post("/deals", status_code=201)
def add_deal(body: DealIn, db: Session = Depends(get_db)):
    d = Deal(**body.model_dump())
    db.add(d)
    db.commit()
    return deal_json(d)


@router.delete("/deals/{deal_id}")
def delete_deal(deal_id: int, db: Session = Depends(get_db)):
    db.delete(get_or_404(db, Deal, deal_id, "Deal"))
    db.commit()
    return {"deleted": True}


# ───────── Feedback & errors ─────────
@router.get("/feedback")
def feedback(db: Session = Depends(get_db)):
    return [{"id": f.id, "text": f.text, "rating": f.rating, "created_at": iso(f.created_at),
             "user": user_brief(db.get(User, f.user_id))}
            for f in db.scalars(select(Feedback).order_by(Feedback.id.desc()).limit(100))]


@router.get("/errors")
def errors(db: Session = Depends(get_db)):
    return [{"id": e.id, "source": e.source, "message": e.message, "detail": e.detail, "count": e.count,
             "last_at": iso(e.last_at)} for e in db.scalars(select(ErrorLog).order_by(ErrorLog.last_at.desc()).limit(100))]


@router.delete("/errors/{error_id}")
def clear_error(error_id: int, db: Session = Depends(get_db)):
    db.delete(get_or_404(db, ErrorLog, error_id, "Error"))
    db.commit()
    return {"deleted": True}
