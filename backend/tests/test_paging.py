"""Long lists page by page: the shared list (cursor), its totals, receipts (cursor) and «что купили» (offset)."""

from tests.conftest import circle_with_members


async def _add(user, circle_id, title, **extra):
    r = await user.post(f"/circles/{circle_id}/items", json={"title": title, **extra})
    assert r.status_code == 201, r.text
    return r.json()


async def test_shared_list_pages_and_its_totals(make_user):
    owner = await make_user("Мама")
    son = await make_user("Сын")
    circle_id = await circle_with_members(owner, son)
    r = await owner.post(
        f"/circles/{circle_id}/items/batch",
        json={"items": [{"title": f"Позиция {n}", "price": "10"} for n in range(7)]},
    )
    assert r.status_code == 201, r.text
    await _add(owner, circle_id, "Лекарство", is_urgent=True, price="5")
    taken = await _add(owner, circle_id, "Хлеб")
    await son.post(f"/circles/{circle_id}/items/claim", json={"item_ids": [taken["id"]]})
    await _add(son, circle_id, "Мой кофе", personal=True)  # nobody else sees it

    # Non-urgent open items, newest first, three at a time.
    seen: list[str] = []
    cursor = None
    pages = 0
    while True:
        params = {"status": "open", "urgent": "false", "limit": 3}
        if cursor:
            params["cursor"] = cursor
        page = (await owner.get(f"/circles/{circle_id}/items", params=params)).json()
        seen += [i["title"] for i in page["items"]]
        pages += 1
        cursor = page["next_cursor"]
        if cursor is None:
            break
    assert pages == 3
    assert seen == [f"Позиция {n}" for n in reversed(range(7))]

    r = await owner.get(f"/circles/{circle_id}/items/summary")
    assert r.status_code == 200, r.text
    assert r.json() == {"open": 8, "urgent": 1, "open_sum": "75.00", "taken": 1, "added_today": 9}


async def test_receipts_page_by_cursor(make_user):
    owner = await make_user()
    circle_id = await circle_with_members(owner)
    for n in range(5):
        await owner.post(f"/circles/{circle_id}/expenses", json={"amount": str(n + 1), "title": f"Чек {n}"})
    page = (await owner.get(f"/circles/{circle_id}/expenses", params={"limit": 2})).json()
    assert [e["title"] for e in page["items"]] == ["Чек 4", "Чек 3"]
    page = (
        await owner.get(f"/circles/{circle_id}/expenses", params={"limit": 2, "cursor": page["next_cursor"]})
    ).json()
    assert [e["title"] for e in page["items"]] == ["Чек 2", "Чек 1"]
    page = (
        await owner.get(f"/circles/{circle_id}/expenses", params={"limit": 2, "cursor": page["next_cursor"]})
    ).json()
    assert [e["title"] for e in page["items"]] == ["Чек 0"]
    assert page["next_cursor"] is None


async def test_purchases_page_by_offset_with_totals_of_all(make_user):
    owner = await make_user()
    circle_id = await circle_with_members(owner)
    for n in range(5):
        await owner.post(f"/circles/{circle_id}/expenses", json={"amount": "10", "title": f"Расход {n}"})

    url = f"/circles/{circle_id}/reports/purchases"
    first = (await owner.get(url, params={"limit": 2})).json()
    assert (first["total"], first["count"], first["next_offset"]) == ("50.00", 5, 2)
    assert len(first["items"]) == 2
    rest = (await owner.get(url, params={"limit": 2, "offset": 4})).json()
    assert len(rest["items"]) == 1 and rest["next_offset"] is None
    titles = [x["title"] for x in first["items"]]
    for offset in (2, 4):
        titles += [x["title"] for x in (await owner.get(url, params={"limit": 2, "offset": offset})).json()["items"]]
    assert sorted(titles) == [f"Расход {n}" for n in range(5)]
    assert (await owner.get(url)).json()["next_offset"] is None  # no limit: everything at once


async def _walk(user, url, limit):
    """Every page of a cursor list, as titles."""
    seen, cursor = [], None
    while True:
        params = {"limit": limit, **({"cursor": cursor} if cursor else {})}
        page = (await user.get(url, params=params)).json()
        seen += [x["title"] for x in page["items"]]
        cursor = page["next_cursor"]
        if cursor is None:
            return seen


async def test_expenses_and_incomes_go_by_the_operation_time(make_user):
    """An entry written later for an earlier time takes its place by time, not by when it was added."""
    me = await make_user()
    pid = (await me.post("/circles/personal", json={"currency": "TJS"})).json()["id"]
    day = "2026-12-20T{}:00+05:00"
    for title, at in [
        ("Проезд", "07:22"),
        ("Тариф", "16:37"),
        ("Обед", "12:05"),
        ("Ещё обед", "12:05"),
        ("Вчера", None),
    ]:
        spent_at = day.format(at) if at else "2026-12-19T20:00:00+05:00"
        r = await me.post(f"/circles/{pid}/expenses", json={"amount": "10", "title": title, "spent_at": spent_at})
        assert r.status_code == 201, r.text
    assert await _walk(me, f"/circles/{pid}/expenses", 2) == ["Тариф", "Ещё обед", "Обед", "Проезд", "Вчера"]

    for title, at in [("Верну деньги", "09:55"), ("Аванс", "09:56"), ("Раньше всех", "06:00")]:
        r = await me.post(
            f"/circles/{pid}/incomes", json={"amount": "100", "title": title, "received_at": day.format(at)}
        )
        assert r.status_code == 201, r.text
    assert await _walk(me, f"/circles/{pid}/incomes", 1) == ["Аванс", "Верну деньги", "Раньше всех"]
