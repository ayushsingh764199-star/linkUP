"""Profiles, follow/unfollow, search, data export and account deletion."""
from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from ..common import has_plus, hidden_from, iso, notify, user_brief
from ..database import get_db
from ..models import Block, Comment, Expense, Follow, Membership, Message, Notification, Post, Squad, User, UserExtra
from ..realtime import hub
from ..security import confirm_password, current_user
from ..storage import delete_files, save_upload, url

router = APIRouter(prefix="/users", tags=["users"])


def counts(db: Session, user_id: int) -> dict:
    return {
        "posts": db.scalar(select(func.count()).select_from(Post).where(Post.author_id == user_id)),
        "followers": db.scalar(select(func.count()).select_from(Follow).where(Follow.following_id == user_id)),
        "following": db.scalar(select(func.count()).select_from(Follow).where(Follow.follower_id == user_id)),
        "squads": db.scalar(select(func.count()).select_from(Membership).where(Membership.user_id == user_id)),
    }


def is_following(db: Session, follower: int, following: int) -> bool:
    return bool(db.scalar(select(Follow.id).where(Follow.follower_id == follower, Follow.following_id == following)))


def me_json(db: Session, u: User) -> dict:
    x = db.get(UserExtra, u.id)
    return {**user_brief(u), "email": u.email, "bio": u.bio, "upi_id": u.upi_id, **counts(db, u.id),
            "is_admin": bool(x and x.is_admin), "two_step": bool(x and x.totp_on), "plus": has_plus(db, u.id),
            "muted": [k for k in (x.muted_kinds if x else "").split(",") if k],
            "hidden_ids": sorted(hidden_from(db, u.id))}


def profile_json(db: Session, u: User, viewer: User) -> dict:
    return {**user_brief(u), "bio": u.bio, **counts(db, u.id), "is_me": u.id == viewer.id,
            "is_following": is_following(db, viewer.id, u.id),
            "follows_you": is_following(db, u.id, viewer.id)}


class ProfileUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=50)
    username: str | None = None
    bio: str | None = Field(default=None, max_length=160)
    upi_id: str | None = Field(default=None, max_length=100)


@router.patch("/me")
def update_me(body: ProfileUpdate, me: User = Depends(current_user), db: Session = Depends(get_db)):
    from .auth import check_username
    if body.name is not None:
        me.name = body.name.strip()
    if body.username is not None:
        me.username = check_username(db, body.username, exclude_id=me.id)
    if body.bio is not None:
        me.bio = body.bio.strip()
    if body.upi_id is not None:
        upi = body.upi_id.strip()
        if upi and "@" not in upi:
            raise HTTPException(422, "A UPI ID looks like name@bank")
        me.upi_id = upi or None
    db.commit()
    return me_json(db, me)


@router.post("/me/avatar")
def upload_avatar(file: UploadFile = File(...), me: User = Depends(current_user), db: Session = Depends(get_db)):
    saved = save_upload(file, "avatars", images_only=True)
    delete_files(saved["path"])  # keep only the small square-ish version
    old = me.avatar
    me.avatar = saved["thumb"]
    db.commit()
    delete_files(old)
    return me_json(db, me)


@router.get("/search")
def search(q: str, me: User = Depends(current_user), db: Session = Depends(get_db)):
    q = q.strip().lower().lstrip("@")
    if not q:
        return []
    like = f"%{q}%"
    rows = db.scalars(select(User).where(or_(User.username.like(like), func.lower(User.name).like(like)),
                                         User.id.not_in(hidden_from(db, me.id)))
                      .order_by(User.username).limit(25))
    return [{**user_brief(u), "is_following": is_following(db, me.id, u.id)} for u in rows]


@router.get("/suggested")
def suggested(me: User = Depends(current_user), db: Session = Depends(get_db)):
    """People in your squads you don't follow yet — the easiest 'add friends' list."""
    my_squads = select(Membership.squad_id).where(Membership.user_id == me.id)
    already = select(Follow.following_id).where(Follow.follower_id == me.id)
    rows = db.scalars(select(User).join(Membership, Membership.user_id == User.id)
                      .where(Membership.squad_id.in_(my_squads), User.id != me.id, User.id.not_in(already),
                             User.id.not_in(hidden_from(db, me.id)))
                      .distinct().limit(20))
    return [user_brief(u) for u in rows]


@router.get("/me/export")
def export_my_data(me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Privacy: everyone can download everything we store about them."""
    return {
        "profile": me_json(db, me) | {"created_at": iso(me.created_at)},
        "posts": [{"id": p.id, "caption": p.caption, "created_at": iso(p.created_at),
                   "media": [url(m.path) for m in p.media]}
                  for p in db.scalars(select(Post).where(Post.author_id == me.id))],
        "comments": [{"post_id": c.post_id, "text": c.text, "created_at": iso(c.created_at)}
                     for c in db.scalars(select(Comment).where(Comment.user_id == me.id))],
        "squads": [{"id": s.id, "name": s.name} for s in db.scalars(
            select(Squad).join(Membership).where(Membership.user_id == me.id))],
        "messages": [{"squad_id": m.squad_id, "text": m.text, "created_at": iso(m.created_at)}
                     for m in db.scalars(select(Message).where(Message.user_id == me.id))],
        "expenses_paid": [{"description": e.description, "amount_paise": e.amount_paise, "created_at": iso(e.created_at)}
                          for e in db.scalars(select(Expense).where(Expense.paid_by == me.id))],
        "following": [user_brief(db.get(User, f.following_id)) for f in db.scalars(
            select(Follow).where(Follow.follower_id == me.id))],
    }


class DeleteIn(BaseModel):
    password: str


@router.post("/me/delete")
def delete_account(body: DeleteIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    confirm_password(me, body.password)
    # Personal data is wiped. The row itself stays as "Deleted user" so friends'
    # money balances and old chat stay correct (they reference this user id).
    files = [me.avatar]
    for p in db.scalars(select(Post).where(Post.author_id == me.id)):
        files += [x for m in p.media for x in (m.path, m.thumb)]
    me.email = f"deleted-{me.id}@linkup.invalid"
    me.username = f"deleted_{me.id}"
    me.name = "Deleted user"
    me.bio, me.avatar, me.upi_id, me.password_hash = "", None, None, "!"
    for model, col in ((Post, Post.author_id), (Comment, Comment.user_id), (Follow, Follow.follower_id),
                       (Follow, Follow.following_id), (Membership, Membership.user_id),
                       (Notification, Notification.user_id), (Block, Block.blocker_id),
                       (Block, Block.blocked_id), (UserExtra, UserExtra.user_id)):
        for row in db.scalars(select(model).where(col == me.id)):
            db.delete(row)
    for m in db.scalars(select(Message).where(Message.user_id == me.id)):
        files.append(m.image)
        m.text, m.image = "", None
    db.commit()
    hub.kick(me.id)
    delete_files(*files)
    return {"deleted": True}


@router.get("/{username}")
def profile(username: str, me: User = Depends(current_user), db: Session = Depends(get_db)):
    u = db.scalar(select(User).where(User.username == username.lower()))
    if not u or u.id in hidden_from(db, me.id):
        raise HTTPException(404, "User not found")
    return profile_json(db, u, me)


@router.post("/{user_id}/follow")
def follow(user_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    target = db.get(User, user_id)
    if not target or user_id in hidden_from(db, me.id):
        raise HTTPException(404, "User not found")
    if target.id == me.id:
        raise HTTPException(400, "You can't follow yourself")
    if not is_following(db, me.id, user_id):
        db.add(Follow(follower_id=me.id, following_id=user_id))
        db.commit()
        notify(db, [user_id], "follow", f"{me.name} started following you", "",
               {"screen": "profile", "username": me.username})
    return profile_json(db, target, me)


@router.delete("/{user_id}/follow")
def unfollow(user_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    row = db.scalar(select(Follow).where(Follow.follower_id == me.id, Follow.following_id == user_id))
    if row:
        db.delete(row)
        db.commit()
    target = db.get(User, user_id)
    if not target:
        raise HTTPException(404, "User not found")
    return profile_json(db, target, me)


@router.get("/{user_id}/followers")
def followers(user_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    rows = db.scalars(select(User).join(Follow, Follow.follower_id == User.id).where(Follow.following_id == user_id))
    return [{**user_brief(u), "is_following": is_following(db, me.id, u.id)} for u in rows]


@router.get("/{user_id}/following")
def following(user_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    rows = db.scalars(select(User).join(Follow, Follow.following_id == User.id).where(Follow.follower_id == user_id))
    return [{**user_brief(u), "is_following": is_following(db, me.id, u.id)} for u in rows]
