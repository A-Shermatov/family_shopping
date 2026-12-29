"""Checkout with quantity and price per unit; partial purchases; «что купили» and spending by category."""

from decimal import Decimal

from tests.conftest import circle_with_members


async def _add(user, circle_id, title, **extra):
    r = await user.post(f"/circles/{circle_id}/items", json={"title": title, **extra})
    assert r.status_code == 201, r.text
    return r.json()


async def _category(user, circle_id, name):
    r = await user.post(f"/circles/{circle_id}/categories", json={"name": name})
    assert r.status_code == 201, r.text
    return r.json()["id"]


async def _claim_all(user, circle_id):
    r = await user.post(f"/circles/{circle_id}/items/claim-all")
    assert r.status_code == 200, r.text


async def _item(user, circle_id, item_id):
    r = await user.get(f"/circles/{circle_id}/items/{item_id}")
    assert r.status_code == 200, r.text
    return r.json()


async def test_quantity_and_unit_price_make_the_sum(make_user):
    owner = await make_user("Мама")
    buyer = await make_user("Сын")
    circle_id = await circle_with_members(owner, buyer)
    meat = await _add(owner, circle_id, "Мясо", quantity="2", unit="кг")
    await _claim_all(buyer, circle_id)

    r = await buyer.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={
            "purchased": [{"item_id": meat["id"], "quantity": "2", "unit": "кг", "unit_price": "85.50"}],
            "extra_items": [{"title": "Яйца", "quantity": "10", "unit": "шт", "unit_price": "1.20"}],
        },
    )
    assert r.status_code == 201, r.text
    expense = r.json()["expense"]
    assert expense["amount"] == "183.00"  # 2 × 85.50 + 10 × 1.20
    lines = {ln["title"]: ln for ln in expense["lines"]}
    assert lines["Мясо"]["amount"] == "171.00"
    assert lines["Мясо"]["unit_price"] == "85.50"
    assert lines["Мясо"]["quantity"] == "2.000"
    assert lines["Яйца"]["unit"] == "шт"
    assert lines["Яйца"]["unit_price"] == "1.20"

    bought = await _item(owner, circle_id, meat["id"])
    assert bought["status"] == "purchased"
    assert bought["price"] == "171.00"
    assert bought["unit_price"] == "85.50"


async def test_less_than_asked_keeps_the_rest_on_the_shared_list(make_user):
    owner = await make_user("Мама")
    buyer = await make_user("Сын")
    circle_id = await circle_with_members(owner, buyer)
    fruit = await _category(owner, circle_id, "Фрукты")
    apples = await _add(owner, circle_id, "Яблоки", quantity="3", unit="кг", unit_price="12", category_id=fruit)
    await _claim_all(buyer, circle_id)

    r = await buyer.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={
            "purchased": [{"item_id": apples["id"], "quantity": "1", "unit": "кг", "unit_price": "12", "rest": "keep"}]
        },
    )
    assert r.status_code == 201, r.text
    assert r.json()["expense"]["amount"] == "12.00"

    bought = await _item(owner, circle_id, apples["id"])
    assert bought["status"] == "purchased"
    assert bought["quantity"] == "1.000"
    assert bought["price"] == "12.00"

    r = await owner.get(f"/circles/{circle_id}/items")
    open_items = [i for i in r.json()["items"] if i["status"] == "open"]
    assert len(open_items) == 1
    rest = open_items[0]
    assert rest["title"] == "Яблоки"
    assert rest["quantity"] == "2.000"
    assert rest["unit"] == "кг"
    assert rest["price"] == "24.00"
    assert rest["category"]["id"] == fruit
    assert rest["carry_over_count"] == 1
    assert rest["created_by"]["id"] == owner.id
    assert rest["is_new"] is False  # not a new request, the same one carried over


async def test_less_than_asked_can_close_the_request(make_user):
    owner = await make_user()
    buyer = await make_user()
    circle_id = await circle_with_members(owner, buyer)
    rice = await _add(owner, circle_id, "Рис", quantity="5", unit="кг")
    await _claim_all(buyer, circle_id)

    r = await buyer.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={"purchased": [{"item_id": rice["id"], "quantity": "3", "price": "45"}]},
    )
    assert r.status_code == 201, r.text
    bought = await _item(owner, circle_id, rice["id"])
    assert bought["quantity"] == "3.000"
    assert bought["unit"] == "кг"  # the asked unit when none was given
    r = await owner.get(f"/circles/{circle_id}/items")
    assert [i for i in r.json()["items"] if i["status"] == "open"] == []


async def test_keeping_the_rest_needs_less_in_the_same_unit(make_user):
    owner = await make_user()
    buyer = await make_user()
    circle_id = await circle_with_members(owner, buyer)
    milk = await _add(owner, circle_id, "Молоко", quantity="2", unit="л")
    await _claim_all(buyer, circle_id)

    for line in (
        {"quantity": "1", "unit": "шт"},  # other unit: can't tell what is left
        {"quantity": "2"},  # everything was bought
    ):
        r = await buyer.post(
            f"/circles/{circle_id}/expenses/checkout",
            json={"purchased": [{"item_id": milk["id"], "price": "10", "rest": "keep", **line}]},
        )
        assert r.status_code == 400, r.text
        assert r.json()["error"]["code"] == "rest_not_applicable"
    # Nothing changed: the item is still mine.
    assert (await _item(owner, circle_id, milk["id"]))["status"] == "assigned"


async def test_rest_of_my_own_wish_stays_in_my_list(make_user):
    owner = await make_user()
    me = await make_user()
    circle_id = await circle_with_members(owner, me)
    wish = await _add(me, circle_id, "Вода", quantity="6", unit="бут", personal=True)

    r = await me.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={"purchased": [{"item_id": wish["id"], "quantity": "2", "price": "8", "rest": "keep"}]},
    )
    assert r.status_code == 201, r.text
    r = await me.get(f"/circles/{circle_id}/items", params={"mine": "true"})
    mine = r.json()["items"]
    assert len(mine) == 1
    assert mine[0]["source"] == "personal"
    assert mine[0]["status"] == "assigned"
    assert mine[0]["quantity"] == "4.000"


async def test_purchases_list_and_spending_by_item_category(make_user):
    owner = await make_user("Мама")
    buyer = await make_user("Сын")
    circle_id = await circle_with_members(owner, buyer)
    fruit = await _category(owner, circle_id, "Фрукты")
    meat_cat = await _category(owner, circle_id, "Мясо")
    kiwi = await _add(owner, circle_id, "Киви", category_id=fruit)
    lemon = await _add(owner, circle_id, "Лимон", category_id=fruit)
    beef = await _add(owner, circle_id, "Говядина", category_id=meat_cat)
    await _claim_all(buyer, circle_id)

    # One receipt: beef has a price, the fruit don't. The receipt has no category of its own.
    r = await buyer.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={
            "purchased": [
                {"item_id": beef["id"], "quantity": "1.5", "unit": "кг", "unit_price": "90"},
                {"item_id": kiwi["id"]},
                {"item_id": lemon["id"]},
            ],
            "amount": "200",
            "place": "Бозор",
        },
    )
    assert r.status_code == 201, r.text
    r = await owner.post(f"/circles/{circle_id}/expenses", json={"amount": "100", "title": "Газ"})
    assert r.status_code == 201, r.text

    r = await owner.get(f"/circles/{circle_id}/reports/summary")
    assert r.status_code == 200, r.text
    by_category = {c["name"]: c["total"] for c in r.json()["by_category"]}
    # 135 for the beef by its own category; the other 65 of the receipt are the unpriced fruit.
    assert by_category == {"Мясо": "135.00", "Фрукты": "65.00", "Без категории": "100.00"}

    r = await owner.get(f"/circles/{circle_id}/reports/purchases")
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["total"] == "300.00"
    assert body["unpriced"] == 2
    rows = {(x["kind"], x["title"]): x for x in body["items"]}
    assert rows[("item", "Говядина")]["amount"] == "135.00"
    assert rows[("item", "Говядина")]["unit_price"] == "90.00"
    assert rows[("item", "Говядина")]["paid_by"]["id"] == buyer.id
    assert rows[("item", "Говядина")]["place"] == "Бозор"
    assert rows[("item", "Киви")]["amount"] is None
    assert rows[("rest", "Киви, Лимон")]["amount"] == "65.00"
    assert rows[("expense", "Газ")]["amount"] == "100.00"

    # One category: its rows add up to its sum in the summary.
    r = await owner.get(f"/circles/{circle_id}/reports/purchases", params={"category_id": fruit})
    assert r.json()["total"] == "65.00"
    assert {x["title"] for x in r.json()["items"]} == {"Киви", "Лимон", "Киви, Лимон"}
    r = await owner.get(f"/circles/{circle_id}/reports/purchases", params={"uncategorized": "true"})
    assert [x["title"] for x in r.json()["items"]] == ["Газ"]
    r = await owner.get(f"/circles/{circle_id}/reports/purchases", params={"paid_by": owner.id})
    assert [x["title"] for x in r.json()["items"]] == ["Газ"]
    r = await owner.get(f"/circles/{circle_id}/reports/purchases", params={"q": "говя"})
    assert [x["title"] for x in r.json()["items"]] == ["Говядина"]

    # The expense itself now tells the quantity, unit price and category of each line.
    r = await owner.get(f"/circles/{circle_id}/expenses")
    receipt = next(e for e in r.json()["items"] if e["place"] == "Бозор")
    beef_line = next(ln for ln in receipt["lines"] if ln["title"] == "Говядина")
    assert beef_line["quantity"] == "1.500"
    assert beef_line["category"]["name"] == "Мясо"


async def test_purchases_without_report_access_show_only_mine(make_user):
    owner = await make_user()
    member = await make_user()
    circle_id = await circle_with_members(owner, member)
    await owner.post(f"/circles/{circle_id}/expenses", json={"amount": "50", "title": "Свет"})
    await member.post(f"/circles/{circle_id}/expenses", json={"amount": "20", "title": "Хлеб"})

    r = await member.get(f"/circles/{circle_id}/reports/purchases", params={"paid_by": owner.id})
    assert r.status_code == 200, r.text
    assert [x["title"] for x in r.json()["items"]] == ["Хлеб"]


async def test_prices_above_the_receipt_are_scaled_to_it(make_user):
    owner = await make_user()
    circle_id = await circle_with_members(owner)
    a = await _add(owner, circle_id, "Сыр")
    b = await _add(owner, circle_id, "Масло")
    await _claim_all(owner, circle_id)
    r = await owner.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={
            "purchased": [{"item_id": a["id"], "price": "60"}, {"item_id": b["id"], "price": "40"}],
            "amount": "90",  # a discount at the till
        },
    )
    assert r.status_code == 201, r.text
    r = await owner.get(f"/circles/{circle_id}/reports/purchases")
    body = r.json()
    assert body["total"] == "90.00"
    assert sorted(x["amount"] for x in body["items"]) == ["36.00", "54.00"]


async def test_one_trip_over_several_circles_takes_quantity_and_rest(make_user):
    owner = await make_user("Мама")
    me = await make_user("Сын")
    family = await circle_with_members(owner, me, name="Семья")
    work = await circle_with_members(owner, me, name="Работа")
    meat = await _add(owner, family, "Мясо", quantity="2", unit="кг")
    tea = await _add(owner, work, "Чай", quantity="3", unit="уп")
    await _claim_all(me, family)
    await _claim_all(me, work)

    r = await me.post(
        "/me/checkout",
        json={
            "groups": [
                {"circle_id": family, "purchased": [{"item_id": meat["id"], "quantity": "2", "unit_price": "80"}]},
                {
                    "circle_id": work,
                    "purchased": [{"item_id": tea["id"], "quantity": "1", "unit_price": "15", "rest": "keep"}],
                },
            ]
        },
    )
    assert r.status_code == 201, r.text
    assert sorted(e["amount"] for e in r.json()["expenses"]) == ["15.00", "160.00"]
    r = await owner.get(f"/circles/{work}/items")
    rest = [i for i in r.json()["items"] if i["status"] == "open"]
    assert [(i["title"], i["quantity"]) for i in rest] == [("Чай", "2.000")]


async def test_a_category_of_my_own_lists_what_its_month_sum_is_made_of(make_user):
    me = await make_user()
    pid = (await me.post("/circles/personal", json={})).json()["id"]
    cats = {c["name"]: c["id"] for c in (await me.get(f"/circles/{pid}/categories")).json()}
    food = cats["Еда вне дома"]
    for amount, title in (("60", "Обед"), ("50", "Кофе")):
        r = await me.post(f"/circles/{pid}/expenses", json={"amount": amount, "title": title, "category_id": food})
        assert r.status_code == 201, r.text
    await me.post(f"/circles/{pid}/expenses", json={"amount": "20", "title": "Автобус", "category_id": cats["Проезд"]})

    spending = (await me.get("/me/spending")).json()
    spent = next(c["spent"] for c in spending["categories"] if c["category_id"] == food)
    r = await me.get(f"/circles/{pid}/reports/purchases", params={"category_id": food})
    assert r.status_code == 200, r.text
    assert r.json()["total"] == spent == "110.00"
    assert {x["title"] for x in r.json()["items"]} == {"Обед", "Кофе"}


async def test_a_request_can_be_closed_for_nothing(make_user):
    """Given as a present, or someone else paid: the receipt is 0 and nobody owes anybody."""
    owner = await make_user("Мама")
    buyer = await make_user("Сын")
    circle_id = await circle_with_members(owner, buyer)
    cake = await _add(owner, circle_id, "Торт")
    milk = await _add(owner, circle_id, "Молоко")
    await _claim_all(buyer, circle_id)

    # Without a price and without a total it is still a mistake.
    r = await buyer.post(f"/circles/{circle_id}/expenses/checkout", json={"purchased": [{"item_id": cake["id"]}]})
    assert r.status_code == 400 and r.json()["error"]["code"] == "amount_required"
    # A total of 0 next to a price is a contradiction.
    r = await buyer.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={"purchased": [{"item_id": cake["id"], "price": "50"}], "amount": "0"},
    )
    assert r.status_code == 400 and r.json()["error"]["code"] == "amount_below_prices"
    # 0 for nothing bought is not a purchase.
    r = await buyer.post(f"/circles/{circle_id}/expenses/checkout", json={"amount": "0"})
    assert r.status_code == 400 and r.json()["error"]["code"] == "amount_required"

    r = await buyer.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={"purchased": [{"item_id": cake["id"]}], "amount": "0", "return_unpurchased": False},
    )
    assert r.status_code == 201, r.text
    assert r.json()["expense"]["amount"] == "0.00"
    assert (await _item(owner, circle_id, cake["id"]))["status"] == "purchased"
    assert (await _item(owner, circle_id, milk["id"]))["status"] != "purchased"

    # Or a price of 0 on the line itself, with no total.
    r = await buyer.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={"purchased": [], "extra_items": [{"title": "Цветы", "price": "0"}], "return_unpurchased": False},
    )
    assert r.status_code == 201, r.text
    assert r.json()["expense"]["amount"] == "0.00"

    summary = (await owner.get(f"/circles/{circle_id}/reports/summary")).json()
    assert Decimal(summary["total"]) == 0
    bought = (await owner.get(f"/circles/{circle_id}/reports/purchases")).json()
    # Free, not «без цены».
    assert sorted((x["title"], x["amount"]) for x in bought["items"]) == [("Торт", "0.00"), ("Цветы", "0.00")]
    assert bought["unpriced"] == 0
    balances = await owner.get(f"/circles/{circle_id}/balances")
    assert balances.status_code == 200, balances.text
    assert all(Decimal(b["amount"]) == 0 for b in balances.json()["balances"])


async def test_each_item_has_its_own_category_and_the_receipt_covers_the_rest(make_user):
    owner = await make_user("Мама")
    buyer = await make_user("Сын")
    circle_id = await circle_with_members(owner, buyer)
    fruit = await _category(owner, circle_id, "Фрукты")
    home = await _category(owner, circle_id, "Для дома")
    food = await _category(owner, circle_id, "Продукты")
    apple = await _add(owner, circle_id, "Яблоки")
    soap = await _add(owner, circle_id, "Мыло", category_id=fruit)  # put in the wrong one
    bread = await _add(owner, circle_id, "Хлеб")
    await _claim_all(buyer, circle_id)

    r = await buyer.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={
            "purchased": [
                {"item_id": apple["id"], "price": "30", "category_id": fruit},
                {"item_id": soap["id"], "price": "20", "category_id": home},
                {"item_id": bread["id"], "price": "5"},
            ],
            "extra_items": [{"title": "Губки", "price": "10", "category_id": home}],
            "category_id": food,  # for what has no category of its own: the bread
        },
    )
    assert r.status_code == 201, r.text
    assert (await _item(owner, circle_id, apple["id"]))["category"]["id"] == fruit
    assert (await _item(owner, circle_id, soap["id"]))["category"]["id"] == home
    assert (await _item(owner, circle_id, bread["id"]))["category"] is None

    summary = (await owner.get(f"/circles/{circle_id}/reports/summary")).json()
    totals = {c["name"]: Decimal(c["total"]) for c in summary["by_category"]}
    assert totals == {"Фрукты": 30, "Для дома": 30, "Продукты": 5}

    # A category from another circle is refused, and nothing is bought.
    other = await circle_with_members(owner)
    alien = await _category(owner, other, "Чужая")
    milk = await _add(owner, circle_id, "Молоко")
    await _claim_all(buyer, circle_id)
    r = await buyer.post(
        f"/circles/{circle_id}/expenses/checkout",
        json={"purchased": [{"item_id": milk["id"], "price": "9", "category_id": alien}]},
    )
    assert r.status_code == 400 and r.json()["error"]["code"] == "category_invalid"
    assert (await _item(owner, circle_id, milk["id"]))["status"] == "assigned"
