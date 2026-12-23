"""Stops password guessing and request floods.

Two layers protect LinkUp (defence in depth):
  1. Nginx on the server limits requests per IP address (see deploy/oracle-setup.sh).
  2. This file: the app itself limits login/sign-up attempts, and keeps working
     even without Nginx (e.g. on your PC).

Login lockout:
  - 5 wrong passwords for one account in 15 minutes → that account is locked for 15 minutes
  - 20 wrong passwords from one IP address in 15 minutes → that IP is blocked for 15 minutes
General limit:
  - more than 30 requests per second from one IP → "429 Too Many Requests"

Note: counters live in this server's memory. With several servers (Step 6/7) they
move to Redis so all servers share them.
"""
import os
import time
from collections import defaultdict, deque

from fastapi import HTTPException, Request
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.responses import JSONResponse

WINDOW = int(os.getenv("LOGIN_WINDOW_SECONDS", "900"))
MAX_FAILS_PER_ACCOUNT = int(os.getenv("MAX_FAILS_PER_ACCOUNT", "5"))
MAX_FAILS_PER_IP = int(os.getenv("MAX_FAILS_PER_IP", "20"))
MAX_SIGNUPS_PER_IP = int(os.getenv("MAX_SIGNUPS_PER_IP_PER_HOUR", "10"))
MAX_REQ_PER_SECOND = int(os.getenv("MAX_REQ_PER_SECOND", "30"))


class _Window:
    """Remembers event times per key and counts those inside the last `seconds`."""

    def __init__(self, seconds: int):
        self.seconds = seconds
        self.events: dict[str, deque] = defaultdict(deque)

    def _trim(self, key: str, now: float) -> deque:
        q = self.events[key]
        while q and q[0] <= now - self.seconds:
            q.popleft()
        if not q:
            self.events.pop(key, None)
            return deque()
        return q

    def count(self, key: str) -> int:
        return len(self._trim(key, time.monotonic()))

    def add(self, key: str) -> int:
        now = time.monotonic()
        q = self._trim(key, now)
        q.append(now)
        self.events[key] = q
        return len(q)

    def retry_after(self, key: str) -> int:
        q = self.events.get(key)
        return max(1, int(q[0] + self.seconds - time.monotonic())) if q else 1

    def clear(self, key: str | None = None):
        if key is None:
            self.events.clear()
        else:
            self.events.pop(key, None)


login_fails_account = _Window(WINDOW)
login_fails_ip = _Window(WINDOW)
signups_ip = _Window(3600)
requests_ip = _Window(1)


def client_ip(request: Request) -> str:
    # Behind Nginx, uvicorn --proxy-headers puts the real visitor IP here.
    return request.client.host if request.client else "unknown"


def _too_many(message: str, seconds: int):
    raise HTTPException(429, f"{message} Try again in {max(1, seconds // 60) if seconds >= 60 else seconds}"
                             f"{' min' if seconds >= 60 else ' s'}.", headers={"Retry-After": str(seconds)})


def check_login_allowed(ip: str, login: str):
    if login_fails_account.count(login) >= MAX_FAILS_PER_ACCOUNT:
        _too_many("Too many wrong passwords for this account.", login_fails_account.retry_after(login))
    if login_fails_ip.count(ip) >= MAX_FAILS_PER_IP:
        _too_many("Too many failed logins from your network.", login_fails_ip.retry_after(ip))


def record_login_failure(ip: str, login: str):
    login_fails_account.add(login)
    login_fails_ip.add(ip)


def record_login_success(login: str):
    login_fails_account.clear(login)  # the real owner got in: reset their counter


def check_signup_allowed(ip: str):
    if signups_ip.count(ip) >= MAX_SIGNUPS_PER_IP:
        _too_many("Too many new accounts from your network.", signups_ip.retry_after(ip))
    signups_ip.add(ip)


class FloodGuard(BaseHTTPMiddleware):
    """Answers 429 to any IP sending more than MAX_REQ_PER_SECOND requests in a second."""

    async def dispatch(self, request, call_next):
        path = request.url.path
        # Photos don't count: opening one album can load 50 thumbnails in a second.
        if path != "/health" and not path.startswith("/media/"):
            if requests_ip.add(client_ip(request)) > MAX_REQ_PER_SECOND:
                return JSONResponse({"detail": "Slow down — too many requests."}, status_code=429,
                                    headers={"Retry-After": "1"})
        return await call_next(request)


def reset_all():
    for w in (login_fails_account, login_fails_ip, signups_ip, requests_ip):
        w.clear()
