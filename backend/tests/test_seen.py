from app.core.db import db, execute, fetch_all
from app.modules.notifications import service as notifications
from app.modules.notifications.push import PushResult
from tests.conftest import circle_with_members


class _Sender:
    def __init__(self) -> None:
        self.shown: list[tuple[str, dict]] = []
        self.silent: list[tuple[str, dict]] = []

    async def send(self, token, title, body, data, tag=None):
        self.shown.append((token, {**data, "tag": tag}))
        return PushResult("ok")

    async def send_data(self, token, data):
        self.silent.append((token, data))
        return PushResult("ok")

    async def close(self):
        return None


async def _new_ids(user, circle_id):
    items = (await user.get(f"/circles/{circle_id}/items")).json()["items"]
    return sorted(i["title"] for i in items if i["is_new"])


async def _new_count(user, circle_id):
    return next(c["new_count"] for c in (await user.get("/circles")).json() if c["id"] == circle_id)


async def test_items_from_others_are_new_until_the_list_is_seen(make_user):
    mom = await make_user("Мама")
    son = await make_user("Сын")
    family = await circle_with_members(mom, son)

    await mom.post(f"/circles/{family}/items/batch", json={"items": [{"title": "Молоко"}, {"title": "Хлеб"}]})
    await son.post(f"/circles/{family}/items", json={"title": "Чипсы"})
    await mom.post(f"/circles/{family}/items", json={"title": "Кофе", "personal": True})

    assert await _new_ids(son, family) == ["Молоко", "Хлеб"]  # not his own
    assert await _new_count(son, family) == 2
    assert await _new_ids(mom, family) == ["Чипсы"]

    r = await son.post(f"/circles/{family}/seen")
    assert r.status_code == 200, r.text
    assert await _new_ids(son, family) == []
    assert await _new_count(son, family) == 0
    assert await _new_count(mom, family) == 1  # only his own view changed

    await mom.post(f"/circles/{family}/items", json={"title": "Сыр"})
    assert await _new_ids(son, family) == ["Сыр"]


async def test_taken_items_do_not_count_as_new(make_user):
    mom = await make_user("Мама")
    son = await make_user("Сын")
    dad = await make_user("Папа")
    family = await circle_with_members(mom, son, dad)
    item = (await mom.post(f"/circles/{family}/items", json={"title": "Хлеб"})).json()
    await dad.post(f"/circles/{family}/items/claim", json={"item_ids": [item["id"]]})
    assert await _new_count(son, family) == 0


async def test_seeing_the_list_clears_its_pushes_on_all_phones(make_user):
    mom = await make_user("Мама")
    son = await make_user("Сын")
    family = await circle_with_members(mom, son)
    await son.patch("/me/notification-settings", json={"quiet_hours": False})  # the test may run at night
    for token in ("phone-one-token-0000000000", "phone-two-token-0000000000"):
        await son.post("/me/devices", json={"token": token, "platform": "android"})

    await mom.post(f"/circles/{family}/items", json={"title": "Хлеб"})
    await mom.post(f"/circles/{family}/items", json={"title": "Лекарство", "is_urgent": True})
    sender = _Sender()
    await notifications.deliver_batch(sender)
    tags = {d["tag"] for _, d in sender.shown}
    assert f"items_added:{family}:{mom.id}" in tags
    assert any(t and t.startswith(f"item_urgent:{family}:") for t in tags)

    await son.post(f"/circles/{family}/seen")
    await notifications.deliver_batch(sender)
    assert sorted(t for t, _ in sender.silent) == ["phone-one-token-0000000000", "phone-two-token-0000000000"]
    assert all(d == {"type": "dismiss", "circle_id": str(family)} for _, d in sender.silent)

    # Nothing new was shown since: looking again sends nothing.
    await son.post(f"/circles/{family}/seen")
    await notifications.deliver_batch(sender)
    assert len(sender.silent) == 2


async def test_seeing_the_list_drops_pushes_still_waiting(make_user):
    mom = await make_user("Мама")
    son = await make_user("Сын")
    family = await circle_with_members(mom, son)
    await son.post("/me/devices", json={"token": "phone-one-token-0000000000", "platform": "android"})
    await mom.post(f"/circles/{family}/items", json={"title": "Хлеб"})
    # As if it were night and the push waited for 07:00.
    async with db.connection() as conn:
        await execute(conn, "UPDATE notification_outbox SET next_attempt_at = NOW(6) + INTERVAL 5 HOUR")

    await son.post(f"/circles/{family}/seen")
    async with db.connection() as conn:
        rows = await fetch_all(
            conn, "SELECT kind, status FROM notification_outbox WHERE user_id = %s AND kind = 'items_added'", (son.id,)
        )
    assert [r["status"] for r in rows] == ["skipped"]
