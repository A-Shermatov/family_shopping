from datetime import date, timedelta
from decimal import Decimal

from app.core import localtime
from app.core.db import db, execute, fetch_all
from app.modules.expenses.service import compute_balances, simplify
from app.modules.items import service as items_service
from tests.conftest import circle_with_members


async def test_suggestions_most_frequent_first_and_private(make_user):
    owner = await make_user("Мама")
    son = await make_user("Сын")
    circle_id = await circle_with_members(owner, son)
    for title in ["Молоко", "молоко", "Хлеб"]:
        await owner.post(f"/circles/{circle_id}/items", json={"title": title, "quantity": "2", "unit": "л"})
    await son.post(f"/circles/{circle_id}/items", json={"title": "Чипсы", "personal": True})

    r = await owner.get(f"/circles/{circle_id}/items/suggestions")
    assert r.status_code == 200, r.text
    titles = [s["title"] for s in r.json()]
    assert titles[0].lower() == "молоко" and r.json()[0]["times"] == 2
    assert r.json()[0]["in_list"] is True
    assert "Чипсы" not in titles  # someone else's personal wish

    r = await owner.get(f"/circles/{circle_id}/items/suggestions", params={"q": "хле"})
    assert [s["title"] for s in r.json()] == ["Хлеб"]
    r = await son.get(f"/circles/{circle_id}/items/suggestions", params={"q": "чип"})
    assert [s["title"] for s in r.json()] == ["Чипсы"]


async def test_sync_version_changes(make_user):
    owner = await make_user()
    circle_id = await circle_with_members(owner)
    v1 = (await owner.get(f"/circles/{circle_id}/sync")).json()["version"]
    assert (await owner.get(f"/circles/{circle_id}/sync")).json()["version"] == v1
    await owner.post(f"/circles/{circle_id}/items", json={"title": "Соль"})
    v2 = (await owner.get(f"/circles/{circle_id}/sync")).json()["version"]
    assert v2 != v1


async def test_recurring_items(make_user):
    owner = await make_user()
    circle_id = await circle_with_members(owner)
    r = await owner.post(
        f"/circles/{circle_id}/recurring",
        json={"title": "Интернет", "item_type": "service", "price": "150", "period": "month"},
    )
    assert r.status_code == 201, r.text
    rule = r.json()
    today = localtime.today()
    assert rule["next_run_on"] == localtime.add_period(today, "month", 1).isoformat()
    items = (await owner.get(f"/circles/{circle_id}/items")).json()["items"]
    assert [(i["title"], i["price"]) for i in items] == [("Интернет", "150.00")]

    # Due again while the previous one is still open: no duplicate, the date moves on.
    await owner.patch(f"/circles/{circle_id}/recurring/{rule['id']}", json={"next_run_on": today.isoformat()})
    assert await items_service.run_due_recurring() == 1
    assert len((await owner.get(f"/circles/{circle_id}/items")).json()["items"]) == 1
    rules = (await owner.get(f"/circles/{circle_id}/recurring")).json()
    assert rules[0]["next_run_on"] > today.isoformat()

    # Paid and gone from the list: the next due date adds it again.
    await owner.delete(f"/circles/{circle_id}/items/{items[0]['id']}")
    await owner.patch(f"/circles/{circle_id}/recurring/{rule['id']}", json={"next_run_on": today.isoformat()})
    assert await items_service.run_due_recurring() == 1
    assert len((await owner.get(f"/circles/{circle_id}/items")).json()["items"]) == 1

    # Paused rules do nothing.
    await owner.patch(
        f"/circles/{circle_id}/recurring/{rule['id']}", json={"is_active": False, "next_run_on": today.isoformat()}
    )
    assert await items_service.run_due_recurring() == 0
    assert (await owner.delete(f"/circles/{circle_id}/recurring/{rule['id']}")).status_code == 200


def test_add_period_month_end():
    assert localtime.add_period(date(2026, 1, 31), "month", 1) == date(2026, 2, 28)
    assert localtime.add_period(date(2026, 12, 15), "month", 1) == date(2027, 1, 15)
    assert localtime.add_period(date(2026, 12, 15), "week", 2) == date(2026, 12, 29)


def test_balances_math():
    t0 = localtime.month_bounds()[0]
    members = [{"user_id": 1, "joined_at": t0}, {"user_id": 2, "joined_at": t0}, {"user_id": 3, "joined_at": t0}]
    later = t0 + timedelta(days=1)
    expenses = [
        {"paid_by_user_id": 1, "amount": Decimal("90"), "spent_at": later},
        {"paid_by_user_id": 2, "amount": Decimal("30"), "spent_at": later},
    ]
    balance = compute_balances(expenses, members, [])
    assert balance == {1: Decimal("50.00"), 2: Decimal("-10.00"), 3: Decimal("-40.00")}
    assert sorted(simplify(balance)) == [(2, 1, Decimal("10.00")), (3, 1, Decimal("40.00"))]
    paid = compute_balances(expenses, members, [{"from_user_id": 3, "to_user_id": 1, "amount": Decimal("40")}])
    assert paid[3] == Decimal("0.00") and paid[1] == Decimal("10.00")


async def test_balances_and_settlements(make_user):
    mom = await make_user("Мама")
    son = await make_user("Сын")
    circle_id = await circle_with_members(mom, son)
    r = await mom.get(f"/circles/{circle_id}/balances")
    assert r.json()["enabled"] is False

    r = await son.patch(f"/circles/{circle_id}", json={"track_balances": True})
    assert r.status_code == 403
    r = await mom.patch(f"/circles/{circle_id}", json={"track_balances": True})
    assert r.json()["track_balances"] is True

    await son.post(f"/circles/{circle_id}/expenses", json={"amount": "100", "title": "Продукты"})
    await son.post(f"/circles/{circle_id}/expenses", json={"amount": "40", "title": "Себе", "shared": False})
    r = await mom.get(f"/circles/{circle_id}/balances")
    body = r.json()
    amounts = {b["user"]["id"]: b["amount"] for b in body["balances"]}
    assert amounts == {son.id: "50.00", mom.id: "-50.00"}
    assert [(t["from_user"]["id"], t["to_user"]["id"], t["amount"]) for t in body["transfers"]] == [
        (mom.id, son.id, "50.00")
    ]

    r = await mom.post(f"/circles/{circle_id}/settlements", json={"to_user_id": son.id, "amount": "50"})
    assert r.status_code == 201, r.text
    body = (await son.get(f"/circles/{circle_id}/balances")).json()
    assert body["transfers"] == []
    assert body["settlements"][0]["can_delete"] is False  # son didn't write it and isn't the owner

    outsider = await make_user()
    r = await son.post(f"/circles/{circle_id}/settlements", json={"to_user_id": outsider.id, "amount": "5"})
    assert r.status_code == 404


async def test_budget_and_warning_push(make_user):
    mom = await make_user("Мама")
    dad = await make_user("Папа")
    circle_id = await circle_with_members(mom, dad)
    r = await mom.patch(f"/circles/{circle_id}", json={"monthly_budget": "1000"})
    assert r.json()["monthly_budget"] == "1000.00"

    await dad.post(f"/circles/{circle_id}/expenses", json={"amount": "500"})
    await dad.post(f"/circles/{circle_id}/expenses", json={"amount": "350"})  # crosses 80%
    r = await mom.get(f"/circles/{circle_id}/budget")
    assert r.json()["spent"] == "850.00" and r.json()["budget"] == "1000.00"
    async with db.connection() as conn:
        rows = await fetch_all(conn, "SELECT user_id, body FROM notification_outbox WHERE kind = 'budget'")
    assert [r["user_id"] for r in rows] == [mom.id]  # dad can't see reports
    assert "80%" in rows[0]["body"]

    # Clearing the budget.
    r = await mom.patch(f"/circles/{circle_id}", json={"monthly_budget": None})
    assert r.json()["monthly_budget"] is None
    async with db.connection() as conn:
        await execute(conn, "DELETE FROM notification_outbox")
