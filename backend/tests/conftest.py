import io
import os
import tempfile

_tmp = tempfile.mkdtemp()
os.environ["DATABASE_URL"] = f"sqlite:///{_tmp}/test.db"
os.environ["MEDIA_DIR"] = f"{_tmp}/media"
os.environ["REMINDERS"] = "off"

import pytest
from fastapi.testclient import TestClient
from PIL import Image

from app.database import Base, engine
from app.main import app


@pytest.fixture(autouse=True)
def fresh_db():
    from app import ratelimit
    ratelimit.reset_all()
    from app import security
    from app.routers import discover, platform
    security._seen.clear()
    discover._cache.clear()
    for w in (discover._calls, platform._errors, platform._feedback):
        w.events.clear()
    ratelimit.MAX_SIGNUPS_PER_IP = 1000  # tests sign up many users from one "IP"
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    yield


@pytest.fixture
def client():
    with TestClient(app) as c:  # "with" runs startup, so live events work too
        yield c


def png(color=(80, 160, 255), size=(800, 600)) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", size, color).save(buf, "PNG")
    return buf.getvalue()


class Person:
    """A logged-in test user: p.get('/feed'), p.post(...), etc."""

    def __init__(self, client, name):
        self.c = client
        r = client.post("/auth/signup", json={"email": f"{name}@test.com", "username": name, "name": name.title(),
                                               "password": "secret123", "is_adult": True})
        assert r.status_code == 201, r.text
        self.token = r.json()["token"]
        self.user = r.json()["user"]
        self.id = self.user["id"]
        self.h = {"Authorization": f"Bearer {self.token}"}

    def get(self, url, **kw):
        return self.c.get(url, headers=self.h, **kw)

    def post(self, url, **kw):
        return self.c.post(url, headers=self.h, **kw)

    def put(self, url, **kw):
        return self.c.put(url, headers=self.h, **kw)

    def patch(self, url, **kw):
        return self.c.patch(url, headers=self.h, **kw)

    def delete(self, url, **kw):
        return self.c.delete(url, headers=self.h, **kw)


@pytest.fixture
def people(client):
    return lambda *names: [Person(client, n) for n in names]
