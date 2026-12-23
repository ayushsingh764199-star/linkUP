"""All settings come from environment variables (12-factor style).

Locally the defaults just work. On AWS (Step 4+) we set these in the server's
environment / Kubernetes secrets instead of hard-coding them.
"""
import os
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent

DATABASE_URL = os.getenv("DATABASE_URL", f"sqlite:///{BASE_DIR / 'linkup.db'}")

# Used to sign login tokens. MUST be changed to a long random value in production.
SECRET_KEY = os.getenv("SECRET_KEY", "dev-only-change-me-this-is-not-secret-0123456789")
PRODUCTION = os.getenv("LINKUP_ENV", "") == "production"  # set in the Docker image
if PRODUCTION and (len(SECRET_KEY) < 32 or SECRET_KEY.startswith("dev-only")):
    # With a known key anyone could forge a login for any user, so refuse to start.
    raise SystemExit("Set SECRET_KEY to a long random value, e.g. from: openssl rand -hex 32")
TOKEN_DAYS = int(os.getenv("TOKEN_DAYS", "30"))

# Where uploaded photos/videos are saved. In Step 4 this moves to AWS S3.
MEDIA_DIR = Path(os.getenv("MEDIA_DIR", BASE_DIR / "media"))
MAX_IMAGE_MB = int(os.getenv("MAX_IMAGE_MB", "15"))
MAX_VIDEO_MB = int(os.getenv("MAX_VIDEO_MB", "100"))

CORS_ORIGINS = os.getenv("CORS_ORIGINS", "*").split(",")

# Background reminder loop ("plan starts in 2 hours"). Tests switch it off.
REMINDERS = os.getenv("REMINDERS", "on") == "on"

# ── Sections 8–12 ──
# Weeks (streaks) and "On this day" use local time. 330 minutes = India (UTC+5:30).
TZ_OFFSET_MIN = int(os.getenv("TZ_OFFSET_MIN", "330"))
CONTACT_EMAIL = os.getenv("CONTACT_EMAIL", "")  # shown on the privacy page

# LinkUp+ subscription. Until both keys are set, billing is off and Plus extras are free.
RAZORPAY_KEY_ID = os.getenv("RAZORPAY_KEY_ID", "")
RAZORPAY_KEY_SECRET = os.getenv("RAZORPAY_KEY_SECRET", "")
RAZORPAY_WEBHOOK_SECRET = os.getenv("RAZORPAY_WEBHOOK_SECRET", "")
PLUS_PRICE_PAISE = int(os.getenv("PLUS_PRICE_PAISE", "4900"))
PLUS_DAYS = 30
FREE_SQUAD_SIZE = 50
PLUS_SQUAD_SIZE = 200
