"""«Мой список» из нескольких кругов: one trip, one expense per circle."""

from tests.conftest import circle_with_members


async def _add(user, circle_id, title, **extra):
    r = await user.post(f"/circles/{circle_id}/items", json={"title": title, **extra})
    assert r.status_code == 201, r.text
    return r.json()


async def _two_circles(make_user):
    """I am in «Семья» and «Работа»; something is taken into work in each."""
    me = await make_user("Я")
    mom = await make_user("Мама")
    boss = await make_user("Коллега")
    family = await circle_with_members(mom, me, name="Семья")
    work = await circle_with_members(boss, me, name="Работа")
    milk = await _add(mom, family, "Молоко", price="24.00")
    bread = await _add(mom, family, "Лепёшки")
    tea = await _add(boss, work, "Чай", price="30.00")
    sugar = await _add(boss, work, "Сахар")
    wish = await _add(me, family, "Кофе", personal=True, price="15.00")
    for circle_id in (family, work):
        r = await me.post(f"/circles/{circle_id}/items/claim-all")
        assert r.status_code == 200, r.text
    return me, family, work, milk, bread, tea, sugar, wish


async def test_one_trip_makes_an_expense_per_circle(make_user):
    me, family, work, milk, bread, tea, sugar, wish = await _two_circles(make_user)

    r = await me.post(
        "/me/checkout",
        json={
            "place": "Ашан",
            "groups": [
                {
                    "circle_id": family,
                    "purchased": [{"item_id": milk["id"], "price": "25.00"}, {"item_id": wish["id"], "price": "15.00"}],
                },
                {
                    "circle_id": work,
                    "purchased": [{"item_id": tea["id"], "price": "30.00"}],
                    # Bought without a request — goes to the circle chosen for it.
                    "extra_items": [{"title": "Печенье", "price": "12.00"}],
                },
            ],
        },
    )
    assert r.status_code == 201, r.text
    body = r.json()
    by_circle = {e["circle_id"]: e for e in body["expenses"]}
    assert set(by_circle) == {family, work}
    assert by_circle[family]["amount"] == "40.00"  # 25 milk + 15 coffee
    assert {ln["title"] for ln in by_circle[family]["lines"]} == {"Молоко", "Кофе"}
    assert by_circle[work]["amount"] == "42.00"  # 30 tea + 12 cookies
    assert {ln["title"] for ln in by_circle[work]["lines"]} == {"Чай", "Печенье"}
    assert all(e["place"] == "Ашан" for e in body["expenses"])
    assert set(body["returned_item_ids"]) == {bread["id"], sugar["id"]}

    # The cookies count only in «Работа»'s report.
    work_expenses = (await me.get(f"/circles/{work}/expenses")).json()["items"]
    assert [e["amount"] for e in work_expenses] == ["42.00"]
    family_expenses = (await me.get(f"/circles/{family}/expenses")).json()["items"]
    assert [e["amount"] for e in family_expenses] == ["40.00"]

    for circle_id in (family, work):
        mine = (await me.get(f"/circles/{circle_id}/items", params={"mine": "true"})).json()["items"]
        assert mine == []


async def test_circle_with_nothing_bought_only_returns_its_items(make_user):
    me, family, work, milk, bread, tea, sugar, wish = await _two_circles(make_user)

    r = await me.post(
        "/me/checkout",
        json={
            "groups": [
                {"circle_id": family, "extra_items": [{"title": "Шоколад", "price": "9.00"}]},
                {"circle_id": work},
            ],
        },
    )
    assert r.status_code == 201, r.text
    body = r.json()
    assert [e["circle_id"] for e in body["expenses"]] == [family]
    assert body["expenses"][0]["amount"] == "9.00"
    assert set(body["returned_item_ids"]) == {milk["id"], bread["id"], tea["id"], sugar["id"]}
    assert body["kept_personal_item_ids"] == [wish["id"]]
    assert (await me.get(f"/circles/{work}/expenses")).json()["items"] == []


async def test_trip_is_all_or_nothing(make_user):
    me, family, work, milk, bread, tea, _sugar, wish = await _two_circles(make_user)

    # «Молоко» belongs to «Семья», not to «Работа»: the family part must not be saved either.
    r = await me.post(
        "/me/checkout",
        json={
            "groups": [
                {"circle_id": family, "purchased": [{"item_id": bread["id"], "price": "8.00"}]},
                {"circle_id": work, "purchased": [{"item_id": milk["id"]}]},
            ],
        },
    )
    assert r.status_code == 409, r.text
    assert (await me.get(f"/circles/{family}/expenses")).json()["items"] == []
    mine = (await me.get(f"/circles/{family}/items", params={"mine": "true"})).json()["items"]
    assert {i["id"] for i in mine} == {milk["id"], bread["id"], wish["id"]}

    r = await me.post("/me/checkout", json={"groups": [{"circle_id": work, "purchased": [{"item_id": tea["id"]}]}]})
    assert r.status_code == 400  # no price and no total
    assert r.json()["error"]["code"] == "amount_required"


async def test_only_my_family_circles(make_user):
    me, family, work, *_ = await _two_circles(make_user)
    stranger = await make_user("Чужой")
    other = await circle_with_members(stranger, name="Чужой круг")
    personal = (await me.post("/circles/personal", json={})).json()["id"]

    r = await me.post("/me/checkout", json={"groups": [{"circle_id": other, "amount": "10"}]})
    assert r.status_code == 404
    r = await me.post("/me/checkout", json={"groups": [{"circle_id": personal, "amount": "10"}]})
    assert r.status_code == 400
    assert r.json()["error"]["code"] == "personal_circle_checkout"
    r = await me.post("/me/checkout", json={"groups": [{"circle_id": family}, {"circle_id": work}]})
    assert r.status_code == 422
    r = await me.post("/me/checkout", json={"groups": [{"circle_id": family, "amount": "5"}, {"circle_id": family}]})
    assert r.status_code == 422
