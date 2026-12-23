"""Splitting money: expenses, balances, 'simplify debts', settle up with UPI.

All amounts are paise (integers). ₹250.50 = 25050.
"""
import csv
import io
from urllib.parse import quote

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..common import get_or_404, has_plus, iso, member_ids, notify, require_member, user_brief
from ..database import get_db
from ..models import Expense, ExpenseShare, Plan, Settlement, User
from ..realtime import hub
from ..security import current_user

router = APIRouter(tags=["money"])


def rupees(paise: int) -> str:
    return f"₹{paise // 100:,}" + (f".{paise % 100:02d}" if paise % 100 else "")


def split_proportional(total: int, weights: dict[int, float]) -> dict[int, int]:
    """Split `total` paise by weights so the parts add up EXACTLY to total
    (largest-remainder method — leftover paise go to the biggest fractions)."""
    wsum = sum(weights.values())
    if wsum <= 0:
        raise HTTPException(422, "Split values must add up to more than zero")
    raw = {u: total * w / wsum for u, w in weights.items()}
    parts = {u: int(v) for u, v in raw.items()}
    leftover = total - sum(parts.values())
    for u in sorted(raw, key=lambda u: raw[u] - parts[u], reverse=True)[:leftover]:
        parts[u] += 1
    return parts


class ExpenseIn(BaseModel):
    description: str = Field(min_length=1, max_length=100)
    amount_paise: int = Field(gt=0, le=10_000_000_00)  # up to ₹1 crore
    paid_by: int
    split: str = Field(default="equal", pattern="^(equal|exact|percent|shares)$")
    participants: list[int] = Field(min_length=1)
    values: dict[int, float] = Field(default_factory=dict)  # exact: paise; percent: %; shares: units
    plan_id: int | None = None


def expense_json(e: Expense, users: dict[int, User]) -> dict:
    return {"id": e.id, "description": e.description, "amount_paise": e.amount_paise,
            "paid_by": user_brief(users.get(e.paid_by)), "plan_id": e.plan_id, "created_at": iso(e.created_at),
            "shares": [{"user": user_brief(users.get(s.user_id)), "amount_paise": s.amount_paise} for s in e.shares]}


def users_by_id(db: Session, ids) -> dict[int, User]:
    return {u.id: u for u in db.scalars(select(User).where(User.id.in_(set(ids))))}


@router.post("/squads/{squad_id}/expenses", status_code=201)
def add_expense(squad_id: int, body: ExpenseIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, squad_id, me)
    members = set(member_ids(db, squad_id))
    people = list(dict.fromkeys(body.participants))
    if body.paid_by not in members or not set(people) <= members:
        raise HTTPException(422, "Everyone in the split must be in the squad")
    if body.plan_id:
        plan = get_or_404(db, Plan, body.plan_id, "Plan")
        if plan.squad_id != squad_id:
            raise HTTPException(422, "That plan is in another squad")

    if body.split == "equal":
        parts = split_proportional(body.amount_paise, {u: 1 for u in people})
    elif body.split == "exact":
        parts = {u: int(round(body.values.get(u, 0))) for u in people}
        if sum(parts.values()) != body.amount_paise:
            raise HTTPException(422, f"Exact amounts add up to {rupees(sum(parts.values()))}, "
                                     f"not {rupees(body.amount_paise)}")
    elif body.split == "percent":
        pct = {u: body.values.get(u, 0) for u in people}
        if abs(sum(pct.values()) - 100) > 0.01:
            raise HTTPException(422, "Percentages must add up to 100")
        parts = split_proportional(body.amount_paise, pct)
    else:
        parts = split_proportional(body.amount_paise, {u: body.values.get(u, 0) for u in people})

    e = Expense(squad_id=squad_id, plan_id=body.plan_id, description=body.description.strip(),
                amount_paise=body.amount_paise, paid_by=body.paid_by, created_by=me.id)
    e.shares = [ExpenseShare(user_id=u, amount_paise=a) for u, a in parts.items() if a > 0]
    db.add(e)
    db.commit()
    payer = db.get(User, body.paid_by)
    for u, a in parts.items():
        if u != body.paid_by and a > 0:
            notify(db, [u], "expense", f"You owe {payer.name} {rupees(a)}", e.description,
                   {"screen": "money", "squad_id": squad_id}, exclude=me.id)
    hub.publish(list(members), {"type": "money_updated", "squad_id": squad_id})
    return expense_json(e, users_by_id(db, [e.paid_by, *parts]))


@router.get("/squads/{squad_id}/expenses")
def list_expenses(squad_id: int, plan_id: int | None = None, me: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, squad_id, me)
    q = select(Expense).where(Expense.squad_id == squad_id)
    if plan_id:
        q = q.where(Expense.plan_id == plan_id)
    rows = list(db.scalars(q.order_by(Expense.id.desc()).limit(200)))
    users = users_by_id(db, [x for e in rows for x in (e.paid_by, *[s.user_id for s in e.shares])])
    return [expense_json(e, users) for e in rows]


def cell(text: str) -> str:
    """Excel runs text starting with = + - @ as a formula. A quote in front stops that."""
    return "'" + text if text[:1] in ("=", "+", "-", "@", "\t", "\r") else text


@router.get("/squads/{squad_id}/expenses.csv")
def expense_report(squad_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    """LinkUp+: every expense and each person's share, for Excel or Google Sheets."""
    require_member(db, squad_id, me)
    if not has_plus(db, me.id):
        raise HTTPException(402, "Expense reports are part of LinkUp+")
    rows = list(db.scalars(select(Expense).where(Expense.squad_id == squad_id).order_by(Expense.id)))
    users = users_by_id(db, member_ids(db, squad_id) + [x for e in rows for x in (e.paid_by, *[s.user_id for s in e.shares])])
    people = sorted(users.values(), key=lambda u: u.name.lower())
    out = io.StringIO()
    w = csv.writer(out)
    w.writerow(["Date", "What", "Paid by", "Total (INR)"] + [cell(u.name) for u in people])
    for e in rows:
        share = {s.user_id: s.amount_paise for s in e.shares}
        w.writerow([e.created_at.date().isoformat(), cell(e.description), cell(users[e.paid_by].name), f"{e.amount_paise / 100:.2f}"]
                   + [f"{share.get(u.id, 0) / 100:.2f}" for u in people])
    return Response("\ufeff" + out.getvalue(), media_type="text/csv; charset=utf-8",
                    headers={"Content-Disposition": f'attachment; filename="linkup-expenses-{squad_id}.csv"'})


@router.delete("/expenses/{expense_id}")
def delete_expense(expense_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    e = get_or_404(db, Expense, expense_id, "Expense")
    m = require_member(db, e.squad_id, me)
    if me.id not in (e.created_by, e.paid_by) and m.role != "admin":
        raise HTTPException(403, "Only who added it, who paid, or an admin can delete it")
    squad_id = e.squad_id
    db.delete(e)
    db.commit()
    hub.publish(member_ids(db, squad_id), {"type": "money_updated", "squad_id": squad_id})
    return {"deleted": True}


def net_balances(db: Session, squad_id: int) -> dict[int, int]:
    """Positive = the squad owes you. Negative = you owe."""
    net: dict[int, int] = {}
    for e in db.scalars(select(Expense).where(Expense.squad_id == squad_id)):
        net[e.paid_by] = net.get(e.paid_by, 0) + e.amount_paise
        for s in e.shares:
            net[s.user_id] = net.get(s.user_id, 0) - s.amount_paise
    for st in db.scalars(select(Settlement).where(Settlement.squad_id == squad_id)):
        net[st.from_user] = net.get(st.from_user, 0) + st.amount_paise
        net[st.to_user] = net.get(st.to_user, 0) - st.amount_paise
    return net


def simplify(net: dict[int, int]) -> list[tuple[int, int, int]]:
    """Fewest payments to settle everyone: biggest debtor pays biggest creditor, repeat."""
    debtors = sorted([[u, -a] for u, a in net.items() if a < 0], key=lambda x: -x[1])
    creditors = sorted([[u, a] for u, a in net.items() if a > 0], key=lambda x: -x[1])
    out, i, j = [], 0, 0
    while i < len(debtors) and j < len(creditors):
        pay = min(debtors[i][1], creditors[j][1])
        out.append((debtors[i][0], creditors[j][0], pay))
        debtors[i][1] -= pay
        creditors[j][1] -= pay
        i += debtors[i][1] == 0
        j += creditors[j][1] == 0
    return out


def upi_link(to: User, paise: int) -> str | None:
    if not to.upi_id:
        return None
    return (f"upi://pay?pa={quote(to.upi_id)}&pn={quote(to.name)}&am={paise / 100:.2f}"
            f"&cu=INR&tn={quote('LinkUp settle up')}")


@router.get("/squads/{squad_id}/balances")
def balances(squad_id: int, me: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, squad_id, me)
    net = net_balances(db, squad_id)
    debts = simplify(net)
    users = users_by_id(db, list(net) + member_ids(db, squad_id))
    total = sum(e.amount_paise for e in db.scalars(select(Expense).where(Expense.squad_id == squad_id)))
    my_share = sum(s.amount_paise for e in db.scalars(select(Expense).where(Expense.squad_id == squad_id))
                   for s in e.shares if s.user_id == me.id)
    return {
        "my_net_paise": net.get(me.id, 0), "total_paise": total, "my_share_paise": my_share,
        "members": [{"user": user_brief(users[u]), "net_paise": net.get(u, 0)} for u in users],
        "debts": [{"from": user_brief(users[f]), "to": user_brief(users[t]), "amount_paise": a,
                   "upi_link": upi_link(users[t], a) if f == me.id else None} for f, t, a in debts],
    }


class SettleIn(BaseModel):
    from_user_id: int | None = None  # leave empty = "I paid"
    to_user_id: int
    amount_paise: int = Field(gt=0)


@router.post("/squads/{squad_id}/settlements", status_code=201)
def settle(squad_id: int, body: SettleIn, me: User = Depends(current_user), db: Session = Depends(get_db)):
    """Record a payment. Either you paid someone, or you confirm someone paid you."""
    require_member(db, squad_id, me)
    frm = body.from_user_id or me.id
    if me.id not in (frm, body.to_user_id) or frm == body.to_user_id:
        raise HTTPException(422, "You can only record payments you made or received")
    members = set(member_ids(db, squad_id))
    if frm not in members or body.to_user_id not in members:
        raise HTTPException(422, "Both people must be in the squad")
    db.add(Settlement(squad_id=squad_id, from_user=frm, to_user=body.to_user_id, amount_paise=body.amount_paise))
    db.commit()
    other = body.to_user_id if frm == me.id else frm
    text = (f"{me.name} paid you {rupees(body.amount_paise)} 💸" if frm == me.id
            else f"{me.name} confirmed your {rupees(body.amount_paise)} payment ✅")
    notify(db, [other], "settle", text, "", {"screen": "money", "squad_id": squad_id})
    hub.publish(list(members), {"type": "money_updated", "squad_id": squad_id})
    return balances(squad_id, me, db)
