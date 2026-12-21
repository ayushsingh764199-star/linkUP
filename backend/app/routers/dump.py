"""Photo dump: everyone's photos/videos from a plan in one shared album."""
from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..common import get_or_404, iso, member_ids, notify, require_member, user_brief
from ..database import get_db
from ..models import DumpMedia, Plan, User
from ..realtime import hub
from ..security import current_user
from ..storage import delete_files, save_upload, url

router = APIRouter(tags=["photo dump"])
MAX_PER_UPLOAD = 30


def media_json(m: DumpMedia, me: User) -> dict:
    return {"id": m.id, "url": url(m.path), "thumb": url(m.thumb), "kind": m.kind, "width": m.width,
            "height": m.height, "uploader": user_brief(m.uploader), "created_at": iso(m.created_at),
            "is_mine": m.uploader_id == me.id}


@router.post("/plans/{plan_id}/media", status_code=201)
def upload(plan_id: int, files: list[UploadFile] = File(...), me: User = Depends(current_user),
           db: Session = Depends(get_db)):
    plan = get_or_404(db, Plan, plan_id, "Plan")
    require_member(db, plan.squad_id, me)
    if len(files) > MAX_PER_UPLOAD:
        raise HTTPException(422, f"Max {MAX_PER_UPLOAD} files at a time")
    rows = []
    for f in files:
        s = save_upload(f, f"dumps/{plan_id}")
        rows.append(DumpMedia(plan_id=plan_id, uploader_id=me.id, path=s["path"], thumb=s["thumb"],
                              kind=s["kind"], width=s["width"], height=s["height"]))
    db.add_all(rows)
    db.commit()
    notify(db, member_ids(db, plan.squad_id, skip_muted=True), "dump",
           f"{me.name} added {len(rows)} {'photo' if len(rows) == 1 else 'photos'} 📸", plan.title,
           {"screen": "dump", "plan_id": plan_id}, exclude=me.id)
    hub.publish(member_ids(db, plan.squad_id), {"type": "dump_updated", "plan_id": plan_id})
    return [media_json(m, me) for m in rows]


@router.get("/plans/{plan_id}/media")
def list_media(plan_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    plan = get_or_404(db, Plan, plan_id, "Plan")
    require_member(db, plan.squad_id, me)
    rows = db.scalars(select(DumpMedia).where(DumpMedia.plan_id == plan_id).order_by(DumpMedia.id.desc()))
    return [media_json(m, me) for m in rows]


@router.delete("/media/{media_id}")
def delete_media(media_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    m = get_or_404(db, DumpMedia, media_id, "Photo")
    plan = db.get(Plan, m.plan_id)
    role = require_member(db, plan.squad_id, me).role
    if m.uploader_id != me.id and role != "admin":
        raise HTTPException(403, "You can only remove your own photos")
    files = (m.path, m.thumb)
    db.delete(m)
    db.commit()
    delete_files(*files)
    return {"deleted": True}
