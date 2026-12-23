"""Squad chat: messages, photos, replies, reactions, pins, @mentions, seen-by,
plus the WebSocket that delivers everything live."""
import asyncio
import json
import re

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile, WebSocket, WebSocketDisconnect
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..common import get_or_404, hidden_from, iso, member_ids, membership, notify, require_member, user_brief
from ..database import SessionLocal, get_db
from ..models import Membership, Message, Reaction, Squad, User
from ..realtime import hub
from ..security import current_user, is_banned, user_from_token
from ..storage import save_upload, url

router = APIRouter(tags=["chat"])
MENTION_RE = re.compile(r"@([a-z0-9._]{3,30})")


def message_json(db: Session, m: Message) -> dict:
    reply = db.get(Message, m.reply_to_id) if m.reply_to_id else None
    grouped: dict[str, list[int]] = {}
    for r in m.reactions:
        grouped.setdefault(r.emoji, []).append(r.user_id)
    return {"id": m.id, "squad_id": m.squad_id, "user": user_brief(m.user), "text": m.text, "image": url(m.image),
            "reply_to": {"id": reply.id, "text": reply.text or "📷 Photo", "user": reply.user.name} if reply else None,
            "pinned": m.pinned, "reactions": grouped, "created_at": iso(m.created_at)}


@router.get("/squads/{squad_id}/messages")
def history(squad_id: int, before_id: int | None = None, limit: int = 40,
            me: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, squad_id, me)
    hidden = hidden_from(db, me.id)
    q = select(Message).where(Message.squad_id == squad_id, Message.user_id.not_in(hidden))
    if before_id:
        q = q.where(Message.id < before_id)
    rows = list(db.scalars(q.order_by(Message.id.desc()).limit(min(limit, 100))))
    rows.reverse()  # oldest first, like a chat screen
    reads = {m.user_id: m.last_read_id for m in db.scalars(select(Membership).where(Membership.squad_id == squad_id))}
    pinned = db.scalars(select(Message).where(Message.squad_id == squad_id, Message.pinned.is_(True),
                                               Message.user_id.not_in(hidden))
                        .order_by(Message.id.desc()).limit(5))
    return {"messages": [message_json(db, m) for m in rows], "read_up_to": reads,
            "pinned": [message_json(db, m) for m in pinned]}


def _post(db: Session, squad_id: int, me: User, text: str, image: str | None, reply_to_id: int | None) -> dict:
    if reply_to_id:
        parent = db.get(Message, reply_to_id)
        if not parent or parent.squad_id != squad_id:
            raise HTTPException(422, "Can't reply to that message")
    m = Message(squad_id=squad_id, user_id=me.id, text=text.strip(), image=image, reply_to_id=reply_to_id)
    db.add(m)
    mine = membership(db, squad_id, me.id)
    db.flush()
    mine.last_read_id = m.id
    db.commit()
    data = message_json(db, m)
    hidden = hidden_from(db, me.id)
    everyone = [u for u in member_ids(db, squad_id) if u not in hidden]
    hub.publish(everyone, {"type": "message", "message": data})

    squad = db.get(Squad, squad_id)
    mentioned = set(MENTION_RE.findall(text.lower()))
    if mentioned:
        ids = list(db.scalars(select(User.id).where(User.username.in_(mentioned), User.id.in_(everyone))))
        notify(db, ids, "mention", f"{me.name} mentioned you in {squad.name}", text[:120],
               {"screen": "chat", "squad_id": squad_id}, exclude=me.id)
    # Everyone else who isn't looking at the app right now gets a notification.
    offline = [u for u in member_ids(db, squad_id, skip_muted=True) if u not in hub.sockets]
    notify(db, offline, "message", f"{squad.emoji} {squad.name}", f"{me.name}: {text[:100] or '📷 Photo'}",
           {"screen": "chat", "squad_id": squad_id}, exclude=me.id)
    return data


class MessageIn(BaseModel):
    text: str = Field(min_length=1, max_length=4000)
    reply_to_id: int | None = None


@router.post("/squads/{squad_id}/messages", status_code=201)
def send(squad_id: int, body: MessageIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, squad_id, me)
    return _post(db, squad_id, me, body.text, None, body.reply_to_id)


@router.post("/squads/{squad_id}/messages/photo", status_code=201)
def send_photo(squad_id: int, file: UploadFile = File(...), text: str = Form(""), reply_to_id: int | None = Form(None),
               me: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, squad_id, me)
    saved = save_upload(file, f"chat/{squad_id}", images_only=True)
    return _post(db, squad_id, me, text[:4000], saved["path"], reply_to_id)


class ReactIn(BaseModel):
    emoji: str = Field(min_length=1, max_length=8)


@router.post("/messages/{message_id}/react")
def react(message_id: int, body: ReactIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Tap an emoji to add it, tap again to remove it."""
    m = get_or_404(db, Message, message_id, "Message")
    require_member(db, m.squad_id, me)
    mine = next((r for r in m.reactions if r.user_id == me.id and r.emoji == body.emoji), None)
    if mine:
        m.reactions.remove(mine)
    else:
        m.reactions.append(Reaction(user_id=me.id, emoji=body.emoji))
    db.commit()
    data = message_json(db, m)
    hub.publish(member_ids(db, m.squad_id), {"type": "message_updated", "message": data})
    return data


@router.post("/messages/{message_id}/pin")
def pin(message_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    m = get_or_404(db, Message, message_id, "Message")
    require_member(db, m.squad_id, me)
    m.pinned = not m.pinned
    db.commit()
    data = message_json(db, m)
    hub.publish(member_ids(db, m.squad_id), {"type": "message_updated", "message": data})
    return data


@router.delete("/messages/{message_id}")
def unsend(message_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    m = get_or_404(db, Message, message_id, "Message")
    if m.user_id != me.id:
        raise HTTPException(403, "You can only unsend your own messages")
    m.text, m.image = "This message was unsent", None
    db.commit()
    data = message_json(db, m)
    hub.publish(member_ids(db, m.squad_id), {"type": "message_updated", "message": data})
    return data


class ReadIn(BaseModel):
    message_id: int


@router.post("/squads/{squad_id}/read")
def mark_read(squad_id: int, body: ReadIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    mine = require_member(db, squad_id, me)
    if body.message_id > mine.last_read_id:
        mine.last_read_id = body.message_id
        db.commit()
        hub.publish(member_ids(db, squad_id), {"type": "read", "squad_id": squad_id, "user_id": me.id,
                                               "message_id": body.message_id})
    return {"ok": True}


@router.websocket("/ws")
async def websocket(ws: WebSocket):
    """The app connects once and keeps the connection open. Its first message must be
    {"type":"auth","token":"<login token>"}. The token is not in the address, because
    addresses end up in server logs.
    It can send {"type":"typing","squad_id":3}; the server pushes events back."""
    await ws.accept()
    try:
        first = json.loads(await asyncio.wait_for(ws.receive_text(), 10))
        token = str(first.get("token", "")) if first.get("type") == "auth" else ""
    except (asyncio.TimeoutError, ValueError, AttributeError, KeyError):
        token = ""
    except WebSocketDisconnect:
        return
    with SessionLocal() as db:
        user = user_from_token(db, token) if token else None
        uid = user.id if user and not is_banned(db, user.id) else None
    if not uid:
        await ws.close(code=4401)
        return
    hub.add(uid, ws)
    try:
        await ws.send_text('{"type":"ready"}')
        while True:
            raw = await ws.receive_text()
            if len(raw) > 2000:
                continue
            try:
                event = json.loads(raw)
                squad_id = int(event.get("squad_id") or 0)
            except (ValueError, TypeError, AttributeError):
                continue
            if event.get("type") == "typing":
                with SessionLocal() as db:
                    if not membership(db, squad_id, uid):
                        continue
                    user = db.get(User, uid)
                    others = [u for u in member_ids(db, squad_id) if u != uid and u not in hidden_from(db, uid)]
                    payload = {"type": "typing", "squad_id": squad_id, "user": user_brief(user)}
                await hub._send(others, payload)
            elif event.get("type") == "ping":
                await ws.send_text('{"type":"pong"}')
    except WebSocketDisconnect:
        pass
    except asyncio.CancelledError:
        raise
    finally:
        hub.disconnect(uid, ws)
