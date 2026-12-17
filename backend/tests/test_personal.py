from app.core import localtime
from tests.conftest import circle_with_members


async def test_personal_space_is_created_once_with_starter_categories(make_user):
    me = await make_user("Азамат")
    r = await me.post("/circles/personal", json={})
    assert r.status_code == 200, r.text
    personal = r.json()
    assert personal["kind"] == "personal" and personal["name"] == "Моё"
    assert (await me.post("/circles/personal", json={})).json()["id"] == personal["id"]

    cats = (await me.get(f"/circles/{personal['id']}/categories")).json()
    assert [c["name"] for c in cats][:3] == ["Еда вне дома", "Проезд", "Такси"]
    assert all(not c["is_global"] for c in cats)  # no grocery categories in «Моё»

    # Personal comes first in the list and nobody can be invited.
    circles = (await me.get("/circles")).json()
    assert circles[0]["id"] == personal["id"]
    r = await me.post(f"/circles/{personal['id']}/invites", json={})
    assert r.status_code == 409


async def test_existing_solo_circle_becomes_personal(make_user):
    me = await make_user()
    friend = await make_user()
    solo = await circle_with_members(me, name="Личное")
    shared = await circle_with_members(me, friend)
    r = await me.post("/circles/personal", json={"from_circle_id": shared})
    assert r.status_code == 409
    r = await me.post("/circles/personal", json={"from_circle_id": solo})
    assert r.status_code == 200, r.text
    assert r.json()["id"] == solo and r.json()["kind"] == "personal"


async def test_inline_category_with_limit_quick_button_and_warning(make_user):
    me = await make_user()
    pid = (await me.post("/circles/personal", json={})).json()["id"]
    r = await me.post(f"/circles/{pid}/categories", json={"name": "Спортзал", "icon": "gym", "monthly_limit": "100"})
    assert r.status_code == 201, r.text
    gym = r.json()
    assert gym["monthly_limit"] == "100.00"

    r = await me.post(
        f"/circles/{pid}/quick-buttons", json={"title": "Спортзал", "amount": "40", "category_id": gym["id"]}
    )
    assert r.status_code == 201, r.text
    button = r.json()
    r = await me.post(f"/circles/{pid}/quick-buttons/{button['id']}/use")
    assert r.status_code == 201, r.text
    assert r.json()["amount"] == "40.00" and r.json()["category"]["id"] == gym["id"]
    r = await me.post(f"/circles/{pid}/quick-buttons/{button['id']}/use", json={"amount": "45"})
    assert r.json()["amount"] == "45.00"  # 85 of 100 → 80% warning

    from app.core.db import db, fetch_all

    async with db.connection() as conn:
        rows = await fetch_all(conn, "SELECT user_id, body FROM notification_outbox WHERE kind = 'budget'")
    assert [r["user_id"] for r in rows] == [me.id]
    assert "«Спортзал»" in rows[0]["body"] and "80%" in rows[0]["body"]

    r = await me.patch(f"/circles/{pid}/categories/{gym['id']}", json={"monthly_limit": None})
    assert r.json()["monthly_limit"] is None
    assert (await me.delete(f"/circles/{pid}/quick-buttons/{button['id']}")).status_code == 200
    assert (await me.get(f"/circles/{pid}/quick-buttons")).json() == []


async def test_all_my_spending(make_user):
    me = await make_user("Я")
    wife = await make_user("Жена")
    pid = (await me.post("/circles/personal", json={})).json()["id"]
    family = await circle_with_members(me, wife)
    cats = {c["name"]: c["id"] for c in (await me.get(f"/circles/{pid}/categories")).json()}

    await me.post(f"/circles/{pid}/expenses", json={"amount": "25", "category_id": cats["Еда вне дома"]})
    await me.post(f"/circles/{pid}/expenses", json={"amount": "3", "category_id": cats["Проезд"]})
    await wife.post(f"/circles/{family}/expenses", json={"amount": "100"})  # shared: my half is 50
    await me.post(f"/circles/{family}/expenses", json={"amount": "30", "shared": False})  # only mine
    await wife.post(f"/circles/{family}/expenses", json={"amount": "70", "shared": False})  # only hers

    # «Кто кому должен» is off in the family: nothing is split, my part is what I paid.
    r = await me.get("/me/spending")
    assert r.status_code == 200, r.text
    s = r.json()
    assert s["own"] == "28.00" and s["family_share"] == "30.00" and s["total"] == "58.00"
    assert s["family"] == [{"circle_id": family, "name": "Семья", "share": "30.00", "mode": "paid"}]

    # Turned on: my unshared 30 + half of the shared 100.
    await me.patch(f"/circles/{family}", json={"track_balances": True})
    s = (await me.get("/me/spending")).json()
    assert s["own"] == "28.00" and s["family_share"] == "80.00" and s["total"] == "108.00"
    assert s["family"] == [{"circle_id": family, "name": "Семья", "share": "80.00", "mode": "share"}]
    top = s["categories"][0]
    assert (top["name"], top["spent"]) == ("Еда вне дома", "25.00")
    today = localtime.today().isoformat()
    assert s["days"] == [{"day": today, "amount": "108.00"}]
    assert (await me.get("/me/spending", params={"month": "2020-13"})).status_code == 422


async def test_checkout_splits_only_the_marked_lines(make_user):
    mom = await make_user("Мама")
    son = await make_user("Сын")
    family = await circle_with_members(mom, son)
    await mom.patch(f"/circles/{family}", json={"track_balances": True})
    milk = (await son.post(f"/circles/{family}/items", json={"title": "Молоко", "price": "20"})).json()
    games = (await son.post(f"/circles/{family}/items", json={"title": "Игра", "price": "100"})).json()
    await son.post(f"/circles/{family}/items/claim-all")
    r = await son.post(
        f"/circles/{family}/expenses/checkout",
        json={
            "purchased": [
                {"item_id": milk["id"], "price": "20"},
                {"item_id": games["id"], "price": "100", "shared": False},
            ],
            "extra_items": [{"title": "Хлеб", "price": "6"}],
        },
    )
    assert r.status_code == 201, r.text
    expense = r.json()["expense"]
    assert expense["amount"] == "126.00" and expense["shared_amount"] == "26.00"
    assert {ln["title"]: ln["shared"] for ln in expense["lines"]} == {"Молоко": True, "Игра": False, "Хлеб": True}

    # Mom owes half of milk + bread only.
    body = (await mom.get(f"/circles/{family}/balances")).json()
    assert [(t["from_user"]["id"], t["to_user"]["id"], t["amount"]) for t in body["transfers"]] == [
        (mom.id, son.id, "13.00")
    ]
