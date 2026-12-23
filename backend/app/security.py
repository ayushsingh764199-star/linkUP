"""Passwords and login tokens.

- Passwords are never stored. We store a *hash*: a one-way scramble with a random
  salt, repeated 200,000 times so guessing is slow for attackers (PBKDF2-SHA256).
- After login the app gets a JWT: a signed token proving "this is user 7" that the
  app sends with every request in the `Authorization: Bearer <token>` header.
"""
import base64
import hashlib
import hmac
import os
from datetime import datetime, timedelta, timezone

import jwt
from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from . import ratelimit
from .config import SECRET_KEY, TOKEN_DAYS
from .database import get_db
from .models import DailyActive, User, UserExtra, utcnow

ITERATIONS = 200_000


def hash_password(password: str) -> str:
    salt = os.urandom(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, ITERATIONS)
    return f"pbkdf2${ITERATIONS}${base64.b64encode(salt).decode()}${base64.b64encode(digest).decode()}"


def verify_password(password: str, stored: str) -> bool:
    try:
        _, iterations, salt_b64, digest_b64 = stored.split("$")
        digest = hashlib.pbkdf2_hmac("sha256", password.encode(), base64.b64decode(salt_b64), int(iterations))
        return hmac.compare_digest(digest, base64.b64decode(digest_b64))  # constant-time compare
    except ValueError:
        return False


def create_token(db: Session, user_id: int) -> str:
    x = db.get(UserExtra, user_id)
    payload = {"sub": str(user_id), "v": x.token_version if x else 0,
               "exp": datetime.now(timezone.utc) + timedelta(days=TOKEN_DAYS)}
    return jwt.encode(payload, SECRET_KEY, algorithm="HS256")


def user_from_token(db: Session, token: str) -> User | None:
    """The user a login token belongs to, if it's genuine and wasn't cancelled."""
    try:
        data = jwt.decode(token, SECRET_KEY, algorithms=["HS256"], options={"require": ["exp", "sub"]})
        user = db.get(User, int(data["sub"]))
    except (jwt.PyJWTError, KeyError, ValueError):
        return None
    if user and user.password_hash == "!":
        return None  # deleted account
    x = db.get(UserExtra, user.id) if user else None
    if x and data.get("v", 0) != x.token_version:
        return None  # "log out everywhere" or a password change happened since
    return user


COMMON = {"password", "password1", "password123", "12345678", "123456789", "1234567890", "qwertyuiop", "qwerty123",
          "11111111", "iloveyou", "abcd1234", "abc12345", "india123", "admin123", "welcome123", "sunshine", "princess"}


def check_new_password(password: str, *about_you: str) -> None:
    low = password.lower()
    if low in COMMON or len(set(low)) < 4:
        raise HTTPException(422, "That password is too easy to guess. Try a short sentence.")
    if any(low == a.lower() for a in about_you if a):
        raise HTTPException(422, "Don't use your name, username or email as the password")


def confirm_password(me: User, password: str) -> None:
    """Asks for the password again before risky changes. A stolen phone can't guess forever."""
    key = f"confirm:{me.id}"
    ratelimit.check_login_allowed(key, key)
    if not verify_password(password, me.password_hash):
        ratelimit.record_login_failure(key, key)
        raise HTTPException(403, "Wrong password")
    ratelimit.record_login_success(key)


# Checked when the username doesn't exist, so both cases take equally long to answer.
DUMMY_HASH = hash_password(os.urandom(16).hex())


bearer = HTTPBearer(auto_error=False)
_seen: set[tuple[str, int]] = set()  # (day, user) pairs already written, so we write once a day


def _mark_active(db: Session, user_id: int) -> None:
    day = utcnow().date().isoformat()
    if (day, user_id) in _seen:
        return
    if any(d != day for d, _ in _seen):
        _seen.clear()
    _seen.add((day, user_id))
    try:
        db.add(DailyActive(day=day, user_id=user_id))
        db.commit()
    except IntegrityError:  # another request got there first
        db.rollback()


def is_banned(db: Session, user_id: int) -> bool:
    x = db.get(UserExtra, user_id)
    return bool(x and x.banned)


def current_user(
    creds: HTTPAuthorizationCredentials | None = Depends(bearer), db: Session = Depends(get_db)
) -> User:
    """Add `me: User = Depends(current_user)` to any endpoint to require login."""
    user = user_from_token(db, creds.credentials) if creds else None
    if not user:
        raise HTTPException(401, "Please log in again")
    if is_banned(db, user.id):
        raise HTTPException(401, "This account has been suspended")
    _mark_active(db, user.id)
    return user


def admin_user(me: User = Depends(current_user), db: Session = Depends(get_db)) -> User:
    x = db.get(UserExtra, me.id)
    if not x or not x.is_admin:
        raise HTTPException(403, "Admins only")
    return me
