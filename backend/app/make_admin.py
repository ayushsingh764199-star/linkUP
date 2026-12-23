"""Make someone an admin (they can then open /admin). Run it on the server:

    python -m app.make_admin ayush                                  (on your PC, inside backend/)
    sudo docker compose exec api python -m app.make_admin ayush     (on AWS, inside /opt/linkup)

It's a server command on purpose: nobody can become admin from the app or the internet.
"""
import sys

from sqlalchemy import select

from .common import extra
from .database import Base, SessionLocal, engine
from .models import User


def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: python -m app.make_admin <username>")
        return 2
    Base.metadata.create_all(bind=engine)
    with SessionLocal() as db:
        u = db.scalar(select(User).where(User.username == sys.argv[1].lower().lstrip("@")))
        if not u:
            print("No user with that username. Sign up in the app first.")
            return 1
        extra(db, u.id).is_admin = True
        db.commit()
        print(f"@{u.username} is now an admin. Open /admin and log in.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
