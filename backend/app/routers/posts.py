"""Instagram-style posts: photos + caption, feed, likes, comments."""
from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from ..common import get_or_404, hidden_from, iso, notify, user_brief
from ..database import get_db
from ..models import Comment, Follow, Post, PostLike, PostMedia, User
from ..security import current_user
from ..storage import delete_files, save_upload, url

router = APIRouter(tags=["posts"])
MAX_MEDIA = 10


def post_json(p: Post, me: User) -> dict:
    return {
        "id": p.id, "author": user_brief(p.author), "caption": p.caption, "created_at": iso(p.created_at),
        "media": [{"url": url(m.path), "thumb": url(m.thumb), "kind": m.kind} for m in p.media],
        "likes": len(p.likes), "liked": any(l.user_id == me.id for l in p.likes),
        "comments": len(p.comments), "is_mine": p.author_id == me.id,
    }


@router.post("/posts", status_code=201)
def create_post(caption: str = Form(""), files: list[UploadFile] = File(...),
                me: User = Depends(current_user), db: Session = Depends(get_db)):
    if not files or len(files) > MAX_MEDIA:
        raise HTTPException(422, f"Add 1–{MAX_MEDIA} photos or videos")
    if len(caption) > 2200:
        raise HTTPException(422, "Caption is too long")
    saved = []
    try:
        for f in files:
            saved.append(save_upload(f, "posts"))
    except HTTPException:
        delete_files(*[x for s in saved for x in (s["path"], s["thumb"])])
        raise
    post = Post(author_id=me.id, caption=caption.strip())
    post.media = [PostMedia(path=s["path"], thumb=s["thumb"], kind=s["kind"], position=i) for i, s in enumerate(saved)]
    db.add(post)
    db.commit()
    return post_json(post, me)


@router.get("/feed")
def feed(before_id: int | None = None, limit: int = 15, me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Posts from you and people you follow, newest first. `before_id` = load more (infinite scroll)."""
    following = select(Follow.following_id).where(Follow.follower_id == me.id)
    q = select(Post).where(or_(Post.author_id == me.id, Post.author_id.in_(following)),
                           Post.author_id.not_in(hidden_from(db, me.id)))
    if before_id:
        q = q.where(Post.id < before_id)
    rows = db.scalars(q.order_by(Post.id.desc()).limit(min(limit, 50)))
    return [post_json(p, me) for p in rows]


@router.get("/users/{user_id}/posts")
def user_posts(user_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    if user_id in hidden_from(db, me.id):
        raise HTTPException(404, "User not found")
    rows = db.scalars(select(Post).where(Post.author_id == user_id).order_by(Post.id.desc()).limit(200))
    return [post_json(p, me) for p in rows]


@router.get("/posts/{post_id}")
def get_post(post_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    return post_json(visible_post(db, post_id, me), me)


@router.delete("/posts/{post_id}")
def delete_post(post_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = get_or_404(db, Post, post_id, "Post")
    if p.author_id != me.id:
        raise HTTPException(403, "You can only delete your own posts")
    files = [x for m in p.media for x in (m.path, m.thumb)]
    db.delete(p)
    db.commit()
    delete_files(*files)
    return {"deleted": True}


@router.post("/posts/{post_id}/like")
def like(post_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = visible_post(db, post_id, me)
    if not any(l.user_id == me.id for l in p.likes):
        p.likes.append(PostLike(user_id=me.id))
        db.commit()
        notify(db, [p.author_id], "like", f"{me.name} liked your post", p.caption[:80],
               {"screen": "post", "post_id": p.id}, exclude=me.id)
    return post_json(p, me)


@router.delete("/posts/{post_id}/like")
def unlike(post_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = get_or_404(db, Post, post_id, "Post")
    for l in list(p.likes):
        if l.user_id == me.id:
            p.likes.remove(l)
    db.commit()
    return post_json(p, me)


def visible_post(db: Session, post_id: int, me: User) -> Post:
    p = get_or_404(db, Post, post_id, "Post")
    if p.author_id in hidden_from(db, me.id):
        raise HTTPException(404, "Post not found")
    return p


class CommentIn(BaseModel):
    text: str = Field(min_length=1, max_length=500)


def comment_json(c: Comment, me: User) -> dict:
    return {"id": c.id, "user": user_brief(c.user), "text": c.text, "created_at": iso(c.created_at),
            "is_mine": c.user_id == me.id}


@router.get("/posts/{post_id}/comments")
def comments(post_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    hidden = hidden_from(db, me.id)
    return [comment_json(c, me) for c in visible_post(db, post_id, me).comments if c.user_id not in hidden]


@router.post("/posts/{post_id}/comments", status_code=201)
def add_comment(post_id: int, body: CommentIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    p = visible_post(db, post_id, me)
    c = Comment(post_id=p.id, user_id=me.id, text=body.text.strip())
    db.add(c)
    db.commit()
    notify(db, [p.author_id], "comment", f"{me.name} commented", c.text[:120],
           {"screen": "post", "post_id": p.id}, exclude=me.id)
    return comment_json(c, me)


@router.delete("/comments/{comment_id}")
def delete_comment(comment_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    c = get_or_404(db, Comment, comment_id, "Comment")
    post = db.get(Post, c.post_id)
    if c.user_id != me.id and (not post or post.author_id != me.id):
        raise HTTPException(403, "Not allowed")
    db.delete(c)
    db.commit()
    return {"deleted": True}
