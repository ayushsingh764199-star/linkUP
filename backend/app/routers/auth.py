import re

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, Field
from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from .. import totp
from ..database import get_db
from ..common import extra
from ..models import User, UserExtra
from ..ratelimit import (check_login_allowed, check_signup_allowed, client_ip, record_login_failure,
                         record_login_success)
from ..realtime import hub
from ..security import DUMMY_HASH, check_new_password, confirm_password, create_token, current_user, hash_password, is_banned, verify_password
from .users import me_json

router = APIRouter(prefix="/auth", tags=["auth"])

USERNAME_RE = re.compile(r"^[a-z0-9._]{3,30}$")
EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


class SignupIn(BaseModel):
    email: str = Field(max_length=254)
    username: str = Field(max_length=30)
    name: str = Field(min_length=1, max_length=50)
    password: str = Field(min_length=8, max_length=128)
    is_adult: bool  # LinkUp is 18+ (photo sharing + payments). The app shows a checkbox.


class LoginIn(BaseModel):
    login: str  # email or username
    password: str
    code: str | None = Field(default=None, max_length=20)  # 2-step login code


def check_username(db: Session, username: str, exclude_id: int | None = None) -> str:
    username = username.strip().lower()
    if not USERNAME_RE.match(username):
        raise HTTPException(422, "Username: 3–30 characters, only letters, numbers, . and _")
    q = select(User).where(User.username == username)
    taken = db.scalar(q)
    if taken and taken.id != exclude_id:
        raise HTTPException(409, "That username is taken")
    return username


@router.post("/signup", status_code=201)
def signup(body: SignupIn, request: Request, db: Session = Depends(get_db)):
    if not body.is_adult:
        raise HTTPException(422, "You must be 18 or older to use LinkUp")
    check_signup_allowed(client_ip(request))  # stops bots mass-creating accounts
    email = body.email.strip().lower()
    if not EMAIL_RE.match(email):
        raise HTTPException(422, "That email doesn't look right")
    if db.scalar(select(User).where(User.email == email)):
        raise HTTPException(409, "An account with this email already exists")
    username = check_username(db, body.username)
    check_new_password(body.password, username, email, body.name)
    user = User(email=email, username=username, name=body.name.strip(), password_hash=hash_password(body.password))
    db.add(user)
    db.commit()
    return {"token": create_token(db, user.id), "user": me_json(db, user)}


@router.post("/login")
def login(body: LoginIn, request: Request, db: Session = Depends(get_db)):
    key = body.login.strip().lower()
    ip = client_ip(request)
    check_login_allowed(ip, key)  # locked after too many wrong passwords
    user = db.scalar(select(User).where(or_(func.lower(User.email) == key, User.username == key)))
    # Same message whether the account exists or not, so attackers can't probe for emails.
    right = verify_password(body.password, user.password_hash if user else DUMMY_HASH)
    if not user or not right:
        record_login_failure(ip, key)
        raise HTTPException(401, "Wrong email/username or password")
    if is_banned(db, user.id):
        raise HTTPException(403, "This account has been suspended")
    x = db.get(UserExtra, user.id)
    if x and x.totp_on:
        if not body.code:
            return {"needs_code": True}  # password was right; the app now asks for the 6 digits
        if not totp.check(x, body.code):
            record_login_failure(ip, key)  # guessing codes locks the account too
            raise HTTPException(401, "That code isn't right")
        db.commit()
    record_login_success(key)
    return {"token": create_token(db, user.id), "user": me_json(db, user)}


@router.get("/me")
def me(me: User = Depends(current_user), db: Session = Depends(get_db)):
    return me_json(db, me)


class PasswordChange(BaseModel):
    current: str = Field(max_length=128)
    new: str = Field(min_length=8, max_length=128)


def _end_other_logins(db: Session, me: User) -> dict:
    extra(db, me.id).token_version += 1
    db.commit()
    hub.kick(me.id)
    return {"token": create_token(db, me.id), "user": me_json(db, me)}  # this device stays in


@router.post("/password")
def change_password(body: PasswordChange, me: User = Depends(current_user), db: Session = Depends(get_db)):
    confirm_password(me, body.current)
    check_new_password(body.new, me.username, me.email, me.name)
    me.password_hash = hash_password(body.new)
    return _end_other_logins(db, me)


@router.post("/logout-others")
def logout_others(me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Lost a phone, or logged in on someone else's? Every other login stops working at once."""
    return _end_other_logins(db, me)
