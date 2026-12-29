from app.core.db import db, fetch_one
from tests.conftest import circle_with_members, register


async def test_wrong_password_keeps_the_account(make_user):
    me = await make_user()
    r = await me.post("/auth/delete-account", json={"password": "not-my-password"})
    assert r.status_code == 400 and r.json()["error"]["code"] == "wrong_password"
    assert (await me.get("/me")).status_code == 200


async def test_deleted_owner_hands_the_family_over_and_loses_everything_personal(client, make_user):
    mom = await make_user("Мама")
    son = await make_user("Сын")
    alone = await make_user("Одна")
    family = await circle_with_members(mom, son)
    solo = await circle_with_members(mom, name="Только я")
    personal = (await mom.post("/circles/personal", json={})).json()["id"]
    await mom.post(f"/circles/{personal}/expenses", json={"amount": "25", "title": "Обед"})
    await mom.post(f"/circles/{family}/expenses", json={"amount": "100", "title": "Продукты"})
    await son.put(f"/users/{mom.id}/alias", json={"alias": "Мамочка"})
    assert (await alone.get("/me")).status_code == 200

    r = await mom.post("/auth/delete-account", json={"password": mom.password})
    assert r.status_code == 200, r.text

    # Sessions end and the old phone no longer signs in.
    assert (await mom.get("/me")).status_code == 401
    r = await client.post("/auth/login", json={"phone": mom.phone, "password": mom.password})
    assert r.status_code == 401

    # The family stays with the son; «Моё» and the circle she was alone in are gone.
    circles = (await son.get("/circles")).json()
    assert [c["id"] for c in circles if c["id"] == family] == [family]
    assert next(c for c in circles if c["id"] == family)["role"] == "owner"
    members = (await son.get(f"/circles/{family}/members")).json()
    assert [m["user"]["id"] for m in members] == [son.id]
    async with db.connection() as conn:
        assert await fetch_one(conn, "SELECT id FROM circles WHERE id IN (%s, %s)", (solo, personal)) is None
        row = await fetch_one(conn, "SELECT phone, email, name, deleted_at FROM users WHERE id = %s", (mom.id,))
        assert row["phone"] == f"deleted-{mom.id}" and row["email"] is None and row["deleted_at"] is not None
        assert await fetch_one(conn, "SELECT 1 FROM user_aliases WHERE target_user_id = %s", (mom.id,)) is None

    # Shared purchases keep their amount, with the payer shown as a deleted user.
    expenses = (await son.get(f"/circles/{family}/expenses")).json()["items"]
    assert [e["amount"] for e in expenses] == ["100.00"]
    assert expenses[0]["paid_by"]["display_name"] == "Удалённый пользователь"

    # The number can sign up again as a new person.
    again = await register(client, "Новая", phone=mom.phone)
    assert again.id != mom.id
