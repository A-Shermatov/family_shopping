from datetime import datetime

from app.core.db import db, execute, fetch_all
from app.modules.notifications import service as notifications
from tests.conftest import circle_with_members


async def _pushes():
    async with db.connection() as conn:
        return await fetch_all(
            conn,
            "SELECT user_id, title, body, collapse_key, next_attempt_at FROM notification_outbox "
            "WHERE kind = 'items_added' ORDER BY id",
        )


async def test_new_items_go_to_everyone_else_merged_per_author(make_user):
    mom = await make_user("Мама")
    son = await make_user("Сын")
    dad = await make_user("Папа")
    family = await circle_with_members(mom, son, dad)
    await son.put(f"/users/{mom.id}/alias", json={"alias": "Мамочка"})

    r = await mom.post(
        f"/circles/{family}/items/batch",
        json={
            "items": [
                {"title": "Молоко", "quantity": "2", "unit": "л"},
                {"title": "Хлеб"},
                {"title": "Кофе", "personal": True},
            ]
        },
    )
    assert r.status_code == 201, r.text
    # A second addition a moment later joins the same queued push.
    await mom.post(f"/circles/{family}/items", json={"title": "Яйца", "quantity": "10", "unit": "шт"})

    rows = await _pushes()
    assert sorted(r["user_id"] for r in rows) == sorted([son.id, dad.id])  # not the author, one each
    by_user = {r["user_id"]: r for r in rows}
    assert by_user[son.id]["title"] == "Семья"
    assert by_user[son.id]["body"] == "Мамочка добавил(а): Молоко 2 л, Хлеб, Яйца 10 шт"
    assert by_user[dad.id]["body"].startswith("Мама добавил(а): ")
    assert "Кофе" not in by_user[dad.id]["body"]  # «себе» stays private
    assert by_user[dad.id]["collapse_key"] == f"items_added:{family}:{mom.id}"

    # Once the worker has taken it, the next addition is a new push (same tag on the phone).
    async with db.connection() as conn:
        await execute(conn, "UPDATE notification_outbox SET attempts = 1, status = 'sent' WHERE kind = 'items_added'")
    await mom.post(f"/circles/{family}/items", json={"title": "Сыр"})
    rows = [r for r in await _pushes() if r["user_id"] == son.id]
    assert [r["body"] for r in rows][-1] == "Мамочка добавил(а): Сыр"


async def test_urgent_items_and_switched_off_settings_get_no_ordinary_push(make_user):
    mom = await make_user("Мама")
    son = await make_user("Сын")
    dad = await make_user("Папа")
    family = await circle_with_members(mom, son, dad)
    r = await dad.patch("/me/notification-settings", json={"new_items": False})
    assert r.status_code == 200 and r.json()["new_items"] is False and r.json()["quiet_hours"] is True

    await mom.post(f"/circles/{family}/items", json={"title": "Лекарство", "is_urgent": True})
    assert await _pushes() == []

    await mom.post(f"/circles/{family}/items", json={"title": "Хлеб"})
    assert [r["user_id"] for r in await _pushes()] == [son.id]


async def test_personal_space_sends_nothing(make_user):
    me = await make_user("Я")
    personal = (await me.post("/circles/personal", json={})).json()["id"]
    await me.post(f"/circles/{personal}/items", json={"title": "Хлеб"})
    assert await _pushes() == []


def test_quiet_hours_wait_until_seven_local():
    # Asia/Dushanbe is UTC+5.
    evening = datetime(2026, 12, 19, 13, 0)  # 18:00 local
    assert notifications._send_at(evening, quiet=True) == datetime(2026, 12, 19, 13, 1)
    night = datetime(2026, 12, 19, 19, 30)  # 00:30 local
    assert notifications._send_at(night, quiet=True) == datetime(2026, 12, 20, 2, 0)  # 07:00 local
    late = datetime(2026, 12, 19, 18, 10)  # 23:10 local
    assert notifications._send_at(late, quiet=True) == datetime(2026, 12, 20, 2, 0)
    assert notifications._send_at(late, quiet=False) == datetime(2026, 12, 19, 18, 11)
