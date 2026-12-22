"""LinkUp API — entry point.

Run:   uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
Docs:  http://localhost:8000/docs
"""
import asyncio
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from sqlalchemy import event

from .config import CORS_ORIGINS, MEDIA_DIR, REMINDERS
from .database import Base, engine
from .ratelimit import FloodGuard
from .realtime import hub
from .routers import auth, chat, dump, money, notifications, plans, posts, squads, users

if engine.dialect.name == "sqlite":
    @event.listens_for(engine, "connect")
    def _sqlite_fk(conn, _):
        conn.execute("PRAGMA foreign_keys=ON")  # SQLite ignores foreign keys unless told

# Creates missing tables. Step 4 replaces this with Alembic migrations.
Base.metadata.create_all(bind=engine)
MEDIA_DIR.mkdir(parents=True, exist_ok=True)


@asynccontextmanager
async def lifespan(app: FastAPI):
    hub.loop = asyncio.get_running_loop()
    task = asyncio.create_task(notifications.reminder_loop()) if REMINDERS else None
    yield
    if task:
        task.cancel()


app = FastAPI(title="LinkUp API", version="0.2.0", lifespan=lifespan)
app.add_middleware(FloodGuard)  # 429 for request floods (Nginx adds a second layer on the server)
app.add_middleware(CORSMiddleware, allow_origins=CORS_ORIGINS, allow_methods=["*"], allow_headers=["*"])

for r in (auth, users, posts, squads, plans, money, dump, chat, notifications):
    app.include_router(r.router)

# Uploaded photos/videos. Step 4: served from S3 + CloudFront instead.
app.mount("/media", StaticFiles(directory=MEDIA_DIR), name="media")


@app.get("/health", tags=["ops"])
def health():
    """Load balancers and Kubernetes call this to check the server is alive."""
    return {"status": "ok", "version": app.version}
