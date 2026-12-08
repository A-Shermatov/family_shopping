import asyncio

from app.core.db import db, fetch_all
from tests.conftest import circle_with_members


async def _add(user, circle_id, title, **extra):
    r = await user.post(f"/circles/{circle_id}/items", json={"title": title, **extra})
    assert r.status_code == 201, r.text
    return r.json()


async def test_claim_is_atomic_under_concurrency(make_user):
    owner = await make_user("Мама")
    brother = await make_user("Брат")
    sister = await make_user("Сестра")
    circle_id = await circle_with_members(owner, brother, sister)
    item = await _add(owner, circle_id, "Хлеб")

    results = await asyncio.gather(
        brother.post(f"/circles/{circle_id}/items/claim", json={"item_ids": [item["id"]]}),
        sister.post(f"/circles/{circle_id}/items/claim", json={"item_ids": [item["id"]]}),
    )
    claimed = [len(r.json()["claimed"]) for r in results]
    assert sorted(claimed) == [0, 1]
    loser = results[claimed.index(0)].json()
    assert loser["unavailable"][0]["reason"] == "already_taken"
    assert loser["unavailable"][0]["assignee"] is not None


async def test_checkout_buys_ticked_and_returns_the_rest(make_user):
    owner = await make_user("Мама")
    buyer = await make_user("Брат")
    circle_id = await circle_with_members(owner, buyer)
    milk = await _add(owner, circle_id, "Молоко", price="24.00", is_urgent=True)
    bread = await _add(owner, circle_id, "Лепёшки", price="12.00")
    internet = await _add(owner, circle_id, "Интернет", item_type="service")
    wish = await _add(buyer, circle_id, "Кофе 3 в 1", personal=True, price="30.00")
    assert wish["status"] == "assigned"
    assert wish["source"] == "personal"

    r = await buyer.post(f"/circles/{circle_id}/items/claim-all")
    assert {i["id"] for i in r.json()["claimed"]} == {milk["id"], bread["id"], internet["id"]}

    r = await buyer.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={
            "purchased": [{"item_id": milk["id"], "price": "25.50"}, {"item_id": bread["id"]}],
            "extra_items": [{"title": "Шоколад", "price": "14.00"}],
            "place": "Панчшанбе бозор",
        },
    )
    assert r.status_code == 201, r.text
    body = r.json()
    # 25.50 (actual milk price) + 14.00 (chocolate); bread had no price on the line.
    assert body["expense"]["amount"] == "39.50"
    assert body["expense"]["place"] == "Панчшанбе бозор"
    assert body["returned_item_ids"] == [internet["id"]]
    assert body["kept_personal_item_ids"] == [wish["id"]]
    assert {ln["title"] for ln in body["expense"]["lines"]} == {"Молоко", "Лепёшки", "Шоколад"}

    r = await owner.get(f"/circles/{circle_id}/items/{internet['id']}")
    returned = r.json()
    assert returned["status"] == "open"
    assert returned["carry_over_count"] == 1
    assert returned["assignee"] is None

    r = await buyer.get(f"/circles/{circle_id}/items", params={"mine": "true"})
    assert [i["id"] for i in r.json()["items"]] == [wish["id"]]

    r = await owner.get(f"/circles/{circle_id}/items/{milk['id']}")
    assert r.json()["status"] == "purchased"
    assert r.json()["price"] == "25.50"


async def test_personal_wishes_are_private(make_user):
    owner = await make_user()
    member = await make_user()
    circle_id = await circle_with_members(owner, member)
    wish = await _add(member, circle_id, "Наушники", personal=True)
    r = await owner.get(f"/circles/{circle_id}/items")
    assert wish["id"] not in [i["id"] for i in r.json()["items"]]
    r = await owner.get(f"/circles/{circle_id}/items/{wish['id']}")
    assert r.status_code == 404


async def test_cannot_checkout_items_of_someone_else(make_user):
    owner = await make_user()
    a = await make_user()
    b = await make_user()
    circle_id = await circle_with_members(owner, a, b)
    item = await _add(owner, circle_id, "Сахар")
    await a.post(f"/circles/{circle_id}/items/claim", json={"item_ids": [item["id"]]})
    r = await b.post(
        f"/circles/{circle_id}/expenses/checkout", json={"purchased": [{"item_id": item["id"]}], "amount": "10"}
    )
    assert r.status_code == 409
    assert r.json()["error"]["code"] == "items_not_assigned"


async def test_release_returns_without_carry_over(make_user):
    owner = await make_user()
    circle_id = await circle_with_members(owner)
    item = await _add(owner, circle_id, "Соль")
    await owner.post(f"/circles/{circle_id}/items/claim", json={"item_ids": [item["id"]]})
    r = await owner.post(f"/circles/{circle_id}/items/release", json={"item_ids": [item["id"]]})
    assert r.status_code == 200
    assert r.json()[0]["status"] == "open"
    assert r.json()[0]["carry_over_count"] == 0


async def test_unplanned_purchase_and_reports(make_user):
    owner = await make_user("Мама")
    member = await make_user("Брат")
    circle_id = await circle_with_members(owner, member)
    cats = {c["name"]: c["id"] for c in (await owner.get(f"/circles/{circle_id}/categories")).json()}

    r = await member.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={
            "extra_items": [{"title": "Яблоки", "price": "20.00"}],
            "category_id": cats["Продукты"],
            "place": "Супермаркет",
            "return_unpurchased": False,
        },
    )
    assert r.status_code == 201, r.text
    r = await owner.post(
        f"/circles/{circle_id}/expenses",
        json={"amount": "120.00", "category_id": cats["Связь и интернет"], "title": "Интернет"},
    )
    assert r.status_code == 201

    # A member without report access sees only their own expenses and no summary.
    r = await member.get(f"/circles/{circle_id}/expenses")
    assert len(r.json()["items"]) == 1
    r = await member.get(f"/circles/{circle_id}/reports/summary")
    assert r.status_code == 403

    r = await owner.patch(f"/circles/{circle_id}/members/{member.id}/permissions", json={"can_view_reports": True})
    assert r.status_code == 200
    r = await member.get(f"/circles/{circle_id}/reports/summary")
    assert r.status_code == 200
    report = r.json()
    assert report["total"] == "140.00"
    assert report["count"] == 2
    assert report["by_type"] == {"product": "20.00", "service": "120.00", "unspecified": "0.00"}
    assert {p["place"] for p in report["by_place"]} == {"Супермаркет", "Не указано"}

    r = await owner.get(f"/circles/{circle_id}/reports/export.csv")
    assert r.status_code == 200
    assert "Яблоки" in r.text


async def test_deleting_expense_returns_items(make_user):
    owner = await make_user()
    circle_id = await circle_with_members(owner)
    item = await _add(owner, circle_id, "Мука")
    await owner.post(f"/circles/{circle_id}/items/claim", json={"item_ids": [item["id"]]})
    r = await owner.post(
        f"/circles/{circle_id}/expenses/checkout", json={"purchased": [{"item_id": item["id"]}], "amount": "40"}
    )
    expense_id = r.json()["expense"]["id"]
    r = await owner.delete(f"/circles/{circle_id}/expenses/{expense_id}")
    assert r.status_code == 200
    r = await owner.get(f"/circles/{circle_id}/items/{item['id']}")
    assert r.json()["status"] == "open"


async def test_urgent_item_queues_push_for_others(make_user):
    owner = await make_user("Мама")
    member = await make_user("Брат")
    circle_id = await circle_with_members(owner, member)
    await member.post("/me/devices", json={"token": "fcm-token-" + "x" * 30, "platform": "android"})
    await member.put(f"/users/{owner.id}/alias", json={"alias": "Мамочка"})
    await _add(owner, circle_id, "Лекарство", is_urgent=True)

    async with db.connection() as conn:
        rows = await fetch_all(conn, "SELECT user_id, kind, body FROM notification_outbox WHERE kind = 'item_urgent'")
    assert [r["user_id"] for r in rows] == [member.id]
    assert rows[0]["body"].startswith("Мамочка")


async def test_batch_add_and_unit_price(make_user):
    owner = await make_user("Мама")
    member = await make_user("Брат")
    circle_id = await circle_with_members(owner, member)
    r = await owner.post(
        f"/circles/{circle_id}/items/batch",
        json={
            "items": [
                {"title": "Молоко", "quantity": "2", "unit": "л", "unit_price": "12.50"},
                {"title": "Хлеб", "price": "8.00"},
                {"title": "Лекарство", "is_urgent": True},
                {"title": "Кофе", "personal": True},
            ]
        },
    )
    assert r.status_code == 201, r.text
    items = {i["title"]: i for i in r.json()}
    assert items["Молоко"]["price"] == "25.00"
    assert items["Молоко"]["unit_price"] == "12.50"
    assert items["Хлеб"]["price"] == "8.00"
    assert items["Хлеб"]["unit_price"] is None
    assert items["Кофе"]["status"] == "assigned"

    # One urgent push for the batch, naming only the urgent item.
    async with db.connection() as conn:
        rows = await fetch_all(conn, "SELECT user_id, body FROM notification_outbox WHERE kind = 'item_urgent'")
    assert [r["user_id"] for r in rows] == [member.id]
    assert "Лекарство" in rows[0]["body"] and "Молоко" not in rows[0]["body"]

    # Changing the quantity keeps price = quantity × unit price.
    milk = items["Молоко"]
    r = await owner.patch(f"/circles/{circle_id}/items/{milk['id']}", json={"quantity": "3"})
    assert r.json()["price"] == "37.50"
    # A total typed by hand replaces the per-unit price.
    r = await owner.patch(f"/circles/{circle_id}/items/{milk['id']}", json={"price": "40"})
    assert r.json()["price"] == "40.00"
    assert r.json()["unit_price"] is None


async def test_batch_is_all_or_nothing(make_user):
    owner = await make_user()
    circle_id = await circle_with_members(owner)
    r = await owner.post(
        f"/circles/{circle_id}/items/batch",
        json={"items": [{"title": "Соль"}, {"title": "Сахар", "category_id": 999999}]},
    )
    assert r.status_code == 400
    r = await owner.get(f"/circles/{circle_id}/items")
    assert r.json()["items"] == []
