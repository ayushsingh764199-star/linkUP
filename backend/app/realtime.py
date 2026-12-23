"""Live updates over WebSockets (new chat messages, typing dots, notifications).

A normal HTTP request is "ask once, get one answer". A WebSocket stays open,
so the server can push events to the app the moment they happen.

Note for Step 6 (Kubernetes): this keeps connections in one server's memory.
With several servers, a message sent to server A must reach users connected to
server B — we'll add Redis pub/sub for that. A classic scaling lesson.
"""
import asyncio
import json
from collections import defaultdict

from fastapi import WebSocket


class Hub:
    def __init__(self):
        self.sockets: dict[int, set[WebSocket]] = defaultdict(set)
        self.loop: asyncio.AbstractEventLoop | None = None

    def add(self, user_id: int, ws: WebSocket):
        self.sockets[user_id].add(ws)

    def disconnect(self, user_id: int, ws: WebSocket):
        self.sockets[user_id].discard(ws)
        if not self.sockets[user_id]:
            self.sockets.pop(user_id, None)

    def online(self, user_ids) -> list[int]:
        return [u for u in user_ids if u in self.sockets]

    async def _send(self, user_ids, event: dict):
        text = json.dumps(event, default=str)
        for uid in set(user_ids):
            for ws in list(self.sockets.get(uid, ())):
                try:
                    await ws.send_text(text)
                except Exception:
                    self.disconnect(uid, ws)

    def publish(self, user_ids, event: dict):
        """Safe to call from normal (non-async) endpoint code."""
        if not self.loop or not user_ids:
            return
        try:
            running = asyncio.get_running_loop()
        except RuntimeError:
            running = None
        if running is self.loop:
            self.loop.create_task(self._send(user_ids, event))
        else:
            asyncio.run_coroutine_threadsafe(self._send(user_ids, event), self.loop)

    def kick(self, user_id: int):
        """Close every open connection of one user (used when an account is suspended)."""
        for ws in list(self.sockets.get(user_id, ())):
            if self.loop:
                asyncio.run_coroutine_threadsafe(ws.close(code=4401), self.loop)


hub = Hub()
