"""LinkUp API — entry point.

Run:   uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
Docs:  http://localhost:8000/docs
"""
import asyncio
import traceback
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from fastapi.staticfiles import StaticFiles
from sqlalchemy import event

from .config import CORS_ORIGINS, MEDIA_DIR, PRODUCTION, REMINDERS
from .database import Base, SessionLocal, engine
from .ratelimit import FloodGuard
from .realtime import hub
from .routers import (admin, auth, chat, discover, dump, fun, money, notifications, plans, platform, posts, safety,
                      squads, users)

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


app = FastAPI(title="LinkUp API", version="0.3.0", lifespan=lifespan,
              # The interactive API docs are for development; the public server doesn't need a map of itself.
              docs_url=None if PRODUCTION else "/docs", redoc_url=None, openapi_url=None if PRODUCTION else "/openapi.json")
app.add_middleware(FloodGuard)  # 429 for request floods (Nginx adds a second layer on the server)
app.add_middleware(CORSMiddleware, allow_origins=CORS_ORIGINS, allow_methods=["*"], allow_headers=["*"])

@app.middleware("http")
async def security_headers(request: Request, call_next):
    res = await call_next(request)
    res.headers.setdefault("X-Content-Type-Options", "nosniff")  # an uploaded file can't pose as a web page
    res.headers.setdefault("X-Frame-Options", "DENY")
    res.headers.setdefault("Referrer-Policy", "no-referrer")
    if request.url.path.startswith("/media/") and res.status_code in (200, 206):
        # File names are random and never reused, so phones can keep them: replays start instantly.
        res.headers.setdefault("Cache-Control", "private, max-age=604800, immutable")
    if request.url.path.startswith(("/auth", "/users/me", "/admin")):
        res.headers.setdefault("Cache-Control", "no-store")
    return res


for r in (auth, users, posts, squads, plans, money, dump, chat, notifications, fun, discover, safety, platform, admin):
    app.include_router(r.router)
app.include_router(admin.page)


@app.exception_handler(Exception)
def crashed(request: Request, exc: Exception):
    """Unexpected errors are saved for the admin page. Users get a plain message, never the details."""
    try:
        with SessionLocal() as db:
            where = getattr(request.scope.get("route"), "path", "?")  # the route, not the URL: no personal data
            platform.log_error(db, "server", f"{request.method} {where}: {type(exc).__name__}",
                               "".join(traceback.format_exception(exc)))
    except Exception:
        pass  # the database may be the thing that broke
    return JSONResponse({"detail": "Something broke on our side. Try again."}, status_code=500)

# Uploaded photos/videos. Step 4: served from S3 + CloudFront instead.
app.mount("/media", StaticFiles(directory=MEDIA_DIR), name="media")


@app.get("/health", tags=["ops"])
def health():
    """Load balancers and Kubernetes call this to check the server is alive."""
    return {"status": "ok", "version": app.version}
