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
TOKEN_DAYS = int(os.getenv("TOKEN_DAYS", "30"))

# Where uploaded photos/videos are saved. In Step 4 this moves to AWS S3.
MEDIA_DIR = Path(os.getenv("MEDIA_DIR", BASE_DIR / "media"))
MAX_IMAGE_MB = int(os.getenv("MAX_IMAGE_MB", "15"))
MAX_VIDEO_MB = int(os.getenv("MAX_VIDEO_MB", "100"))

CORS_ORIGINS = os.getenv("CORS_ORIGINS", "*").split(",")

# Background reminder loop ("plan starts in 2 hours"). Tests switch it off.
REMINDERS = os.getenv("REMINDERS", "on") == "on"
