from app.core.db import db, execute, fetch_value
from app.modules.realtime.hub import Connection, Hub, cleanup_old_changes
from tests.conftest import circle_with_members


class FakeSocket:
    def __init__(self) -> None:
        self.sent: list[dict] = []

    async def send_json(self, message: dict) -> None:
        self.sent.append(message)

    async def close(self) -> None:
        pass


async def test_hub_tells_only_members_what_changed(make_user):
    mom = await make_user("Мама")
    son = await make_user("Сын")
    family = await circle_with_members(mom)
    other = await circle_with_members(son, name="Работа")

    hub = Hub()  # separate from the app's hub so its loop doesn't race with the test
    a = Connection(FakeSocket(), mom.id, {family})
    b = Connection(FakeSocket(), son.id, {other})
    hub.add(a)
    hub.add(b)
    await hub.poll_once()  # starts from «now»

    await mom.post(f"/circles/{family}/items", json={"title": "Молоко"})
    await hub.poll_once()
    assert a.ws.sent == [{"type": "changed", "circle_ids": [family], "circles": False}]
    assert b.ws.sent == []

    # The son joins the family circle: his socket follows it right away.
    r = await mom.post(f"/circles/{family}/invites", json={})
    r = await son.post("/circles/join", json={"code": r.json()["code"]})
    await mom.post(f"/circles/{family}/join-requests/{r.json()['id']}/approve")
    await hub.poll_once()
    assert b.ws.sent[-1] == {"type": "changed", "circle_ids": [family], "circles": True}
    assert b.circle_ids == {family, other}

    # Renaming yourself reaches everyone in your circles; last_seen updates don't.
    a.ws.sent.clear()
    await mom.get("/me")
    await hub.poll_once()
    assert a.ws.sent == []
    await mom.patch("/me", json={"name": "Мамочка"})
    await hub.poll_once()
    assert a.ws.sent == [{"type": "changed", "circle_ids": [family], "circles": False}]

    hub.remove(a)
    hub.remove(b)
    assert hub.size == 0


async def test_change_log_is_trimmed():
    async with db.connection() as conn:
        await execute(
            conn, "INSERT INTO circle_changes (circle_id, created_at) VALUES (1, NOW(6) - INTERVAL 1 HOUR), (1, NOW(6))"
        )
    await cleanup_old_changes()
    async with db.connection() as conn:
        assert await fetch_value(conn, "SELECT COUNT(*) FROM circle_changes") == 1
