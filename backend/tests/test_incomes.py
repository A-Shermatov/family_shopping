from datetime import UTC, datetime, timedelta

from tests.conftest import circle_with_members


async def _personal(me) -> int:
    return (await me.post("/circles/personal", json={})).json()["id"]


async def test_income_sources_start_with_defaults_and_can_be_added_inline(make_user):
    me = await make_user()
    pid = await _personal(me)
    r = await me.get(f"/circles/{pid}/income-sources")
    assert r.status_code == 200, r.text
    assert [s["name"] for s in r.json()] == ["Зарплата", "Подарок", "Долг", "Другое"]
    # Asked again: no second set.
    assert len((await me.get(f"/circles/{pid}/income-sources")).json()) == 4

    r = await me.post(f"/circles/{pid}/income-sources", json={"name": " Подработка ", "icon": "salary"})
    assert r.status_code == 201, r.text
    side = r.json()
    assert side["name"] == "Подработка" and side["sort_order"] == 4

    r = await me.patch(f"/circles/{pid}/income-sources/{side['id']}", json={"name": "Фриланс"})
    assert r.json()["name"] == "Фриланс"
    assert (await me.delete(f"/circles/{pid}/income-sources/{side['id']}")).status_code == 200
    assert "Фриланс" not in [s["name"] for s in (await me.get(f"/circles/{pid}/income-sources")).json()]


async def test_balance_counts_from_the_first_income(make_user):
    me = await make_user()
    pid = await _personal(me)
    sources = {s["name"]: s["id"] for s in (await me.get(f"/circles/{pid}/income-sources")).json()}

    # Spent before any income was recorded: not part of the balance.
    old = (datetime.now(UTC) - timedelta(days=3)).isoformat()
    await me.post(f"/circles/{pid}/expenses", json={"amount": "40", "spent_at": old})
    r = await me.get(f"/circles/{pid}/balance")
    assert r.status_code == 200, r.text
    assert r.json()["balance"] == "0.00" and r.json()["since"] is None

    r = await me.post(f"/circles/{pid}/incomes", json={"amount": "3000", "source_id": sources["Зарплата"]})
    assert r.status_code == 201, r.text
    salary = r.json()
    assert salary["source"]["name"] == "Зарплата" and salary["currency"] == "TJS"
    await me.post(
        f"/circles/{pid}/incomes", json={"amount": "200", "source_id": sources["Подарок"], "title": "От брата"}
    )
    await me.post(f"/circles/{pid}/expenses", json={"amount": "25"})
    await me.post(f"/circles/{pid}/expenses", json={"amount": "3.50"})

    b = (await me.get(f"/circles/{pid}/balance")).json()
    assert b["balance"] == "3171.50"  # 3200 − 28.50; the 40 from before doesn't count
    assert b["month_income"] == "3200.00"
    assert [(s["name"], s["amount"]) for s in b["month_sources"]] == [("Зарплата", "3000.00"), ("Подарок", "200.00")]
    assert b["since"] is not None

    page = (await me.get(f"/circles/{pid}/incomes")).json()
    assert [i["amount"] for i in page["items"]] == ["200.00", "3000.00"]
    assert page["items"][0]["title"] == "От брата"

    assert (await me.delete(f"/circles/{pid}/incomes/{salary['id']}")).status_code == 200
    assert (await me.get(f"/circles/{pid}/balance")).json()["balance"] == "171.50"
    assert (await me.delete(f"/circles/{pid}/incomes/{salary['id']}")).status_code == 404


async def test_incomes_only_in_personal_and_only_your_own(make_user):
    me = await make_user()
    wife = await make_user()
    pid = await _personal(me)
    family = await circle_with_members(me, wife)

    for url in ("income-sources", "incomes", "balance"):
        r = await me.get(f"/circles/{family}/{url}")
        assert r.status_code == 409 and r.json()["error"]["code"] == "personal_only", url
    r = await me.post(f"/circles/{family}/incomes", json={"amount": "10"})
    assert r.status_code == 409

    # Someone else's «Моё» is not reachable, nor are its sources.
    assert (await wife.get(f"/circles/{pid}/balance")).status_code == 404
    wife_pid = await _personal(wife)
    my_source = (await me.get(f"/circles/{pid}/income-sources")).json()[0]["id"]
    r = await wife.post(f"/circles/{wife_pid}/incomes", json={"amount": "10", "source_id": my_source})
    assert r.status_code == 404

    future = (datetime.now(UTC) + timedelta(days=1)).isoformat()
    r = await me.post(f"/circles/{pid}/incomes", json={"amount": "10", "received_at": future})
    assert r.status_code == 400


async def test_balance_subtracts_my_part_in_family_circles(make_user):
    me = await make_user()
    wife = await make_user()
    pid = await _personal(me)
    family = await circle_with_members(me, wife)

    await me.post(f"/circles/{pid}/incomes", json={"amount": "3000"})
    await me.post(f"/circles/{pid}/expenses", json={"amount": "30"})
    await me.post(f"/circles/{family}/expenses", json={"amount": "2600"})  # I paid it in the family
    await wife.post(f"/circles/{family}/expenses", json={"amount": "500"})  # she paid: not mine

    # Same total as «Потрачено в этом месяце»: 30 + 2600.
    assert (await me.get("/me/spending")).json()["total"] == "2630.00"
    b = (await me.get(f"/circles/{pid}/balance")).json()
    assert b["balance"] == "370.00" and b["month_spent"] == "2630.00"

    # «Кто кому должен» on: my part is half of each shared expense (1300 + 250).
    await me.patch(f"/circles/{family}", json={"track_balances": True})
    b = (await me.get(f"/circles/{pid}/balance")).json()
    assert b["month_spent"] == "1580.00" and b["balance"] == "1420.00"
