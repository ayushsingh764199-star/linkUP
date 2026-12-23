"""Two-factor login codes (TOTP, RFC 6238) — the 6 digits Google Authenticator shows.

Phone and server share one secret. Both compute HMAC(secret, current 30-second step),
so they show the same code without talking to each other.
"""
import base64
import hashlib
import hmac
import json
import secrets
import struct
import time

from .models import UserExtra


def new_secret() -> str:
    return base64.b32encode(secrets.token_bytes(20)).decode()


def code_at(secret: str, step: int) -> str:
    digest = hmac.new(base64.b32decode(secret), struct.pack(">Q", step), hashlib.sha1).digest()
    pos = digest[-1] & 15
    number = struct.unpack(">I", digest[pos:pos + 4])[0] & 0x7FFFFFFF
    return f"{number % 1_000_000:06d}"


def _hash(code: str) -> str:
    return hashlib.sha256(code.encode()).hexdigest()


def new_recovery_codes(x: UserExtra) -> list[str]:
    codes = [secrets.token_hex(5) for _ in range(8)]  # 40 random bits each, only hashes are stored
    x.recovery_codes = json.dumps([_hash(c) for c in codes])
    return codes


def check(x: UserExtra, code: str) -> bool:
    """True if the code is right. Each code works once (also stops someone replaying it)."""
    code = code.strip().replace(" ", "").lower()
    now = int(time.time()) // 30
    for step in (now - 1, now, now + 1):  # allow the phone clock to be ~30 s off
        if step > x.totp_last_step and hmac.compare_digest(code_at(x.totp_secret, step).encode(), code.encode()):
            x.totp_last_step = step
            return True
    left = json.loads(x.recovery_codes)
    if _hash(code) in left:
        left.remove(_hash(code))
        x.recovery_codes = json.dumps(left)
        return True
    return False
