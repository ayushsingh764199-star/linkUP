import pytest
from fastapi.testclient import TestClient

from app import main


@pytest.fixture
def client(tmp_path, monkeypatch):
    monkeypatch.setattr(main, "DB", str(tmp_path / "test.db"))   # an empty database for each test
    return TestClient(main.app)


def test_health(client):
    assert client.get("/health").json() == {"status": "ok"}


def test_most_votes_wins(client):
    for name, day in [("Meera", "sat"), ("Zoya", "sat"), ("Kabir", "fri")]:
        assert client.post("/votes", json={"name": name, "day": day}).status_code == 201
    assert client.get("/votes").json() == {"results": {"sat": 2, "fri": 1}, "winner": "sat"}


def test_changing_your_mind_counts_once(client):
    client.post("/votes", json={"name": "Meera", "day": "sat"})
    client.post("/votes", json={"name": "Meera", "day": "sun"})
    assert client.get("/votes").json()["results"] == {"sun": 1}


def test_bad_day_is_refused(client):
    assert client.post("/votes", json={"name": "Meera", "day": "monday"}).status_code == 422


def test_nobody_can_inject_sql(client):
    evil = "x'; DROP TABLE votes; --"
    client.post("/votes", json={"name": evil, "day": "sat"})
    assert client.get("/votes").json()["results"] == {"sat": 1}


def test_removing_someone_unknown(client):
    assert client.delete("/votes/nobody").status_code == 404
