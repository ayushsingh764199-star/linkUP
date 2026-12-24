"""Mini LinkUp: friends vote for a day."""
import os
import sqlite3
from contextlib import closing

from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

DB = os.getenv("DB_FILE", "votes.db")          # a setting from outside, not in the code
app = FastAPI(title="Mini LinkUp")


def connect():
    db = sqlite3.connect(DB)
    db.row_factory = sqlite3.Row               # rows behave like dictionaries
    db.execute("""CREATE TABLE IF NOT EXISTS votes (
        name TEXT PRIMARY KEY,                 -- one vote per person
        day  TEXT NOT NULL)""")
    return db


class Vote(BaseModel):                         # FastAPI checks the data with this
    name: str = Field(min_length=1, max_length=30)
    day: str = Field(pattern="^(fri|sat|sun)$")


@app.get("/health")
def health():
    return {"status": "ok"}


@app.post("/votes", status_code=201)
def vote(v: Vote):
    with closing(connect()) as db, db:         # closes and saves by itself
        # The ? keeps the data apart from the SQL, so nobody can inject commands.
        db.execute("INSERT INTO votes VALUES (?, ?) "
                   "ON CONFLICT(name) DO UPDATE SET day = excluded.day", (v.name, v.day))
    return {"saved": v.name}


@app.get("/votes")
def results():
    with closing(connect()) as db:
        rows = db.execute("SELECT day, COUNT(*) AS n FROM votes GROUP BY day ORDER BY n DESC, day").fetchall()
    return {"results": {r["day"]: r["n"] for r in rows}, "winner": rows[0]["day"] if rows else None}


@app.delete("/votes/{name}", status_code=204)
def remove(name: str):
    with closing(connect()) as db, db:
        if db.execute("DELETE FROM votes WHERE name = ?", (name,)).rowcount == 0:
            raise HTTPException(404, "That person hasn't voted")
