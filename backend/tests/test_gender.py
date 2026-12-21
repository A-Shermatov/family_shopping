from app.core.db import db, fetch_all
from app.core.grammar import past
from tests.conftest import circle_with_members, console_sender, new_phone


async def _bodies(kind: str) -> dict[int, str]:
    async with db.connection() as conn:
        rows = await fetch_all(
            conn, "SELECT user_id, body FROM notification_outbox WHERE kind = %s ORDER BY id", (kind,)
        )
    return {r["user_id"]: r["body"] for r in rows}


def test_past_tense_agrees_with_gender():
    assert past("добавил", "male") == "добавил"
    assert past("добавил", "female") == "добавила"
    assert past("добавил", None) == "добавил(а)"


async def test_gender_is_optional_and_can_be_set_and_cleared(make_user):
    me = await make_user("Зарина")
    assert (await me.get("/me")).json()["gender"] is None  # old accounts and new ones without it

    r = await me.patch("/me", json={"gender": "female"})
    assert r.status_code == 200 and r.json()["gender"] == "female"
    r = await me.patch("/me", json={"name": "Зарина Ш."})  # other edits leave it alone
    assert r.json()["gender"] == "female"
    r = await me.patch("/me", json={"gender": "other"})
    assert r.status_code == 422
    r = await me.patch("/me", json={"gender": None})
    assert r.status_code == 200 and r.json()["gender"] is None


async def test_gender_at_registration(client):
    phone = new_phone()
    await client.post("/auth/request-code", json={"phone": phone, "purpose": "register"})
    r = await client.post(
        "/auth/register",
        json={
            "phone": phone,
            "code": console_sender().sent[phone],
            "name": "Фируз",
            "password": "secret-pass-123",
            "gender": "male",
        },
    )
    assert r.status_code == 201, r.text
    me = await client.get("/me", headers={"Authorization": f"Bearer {r.json()['access_token']}"})
    assert me.json()["gender"] == "male"


async def test_pushes_and_people_follow_the_actors_gender(make_user):
    mom = await make_user("Мама")
    son = await make_user("Сын")
    dad = await make_user("Папа")
    family = await circle_with_members(mom, son, dad)
    await mom.patch("/me", json={"gender": "female"})
    await son.patch("/me", json={"gender": "male"})

    r = await mom.post(f"/circles/{family}/items", json={"title": "Хлеб"})
    item = r.json()
    assert item["created_by"]["gender"] == "female"
    pushes = await _bodies("items_added")
    assert pushes[son.id] == "Мама добавила: Хлеб"

    await dad.post(f"/circles/{family}/items", json={"title": "Чай"})  # no gender: neutral text
    async with db.connection() as conn:
        rows = await fetch_all(
            conn, "SELECT body FROM notification_outbox WHERE kind = 'items_added' AND user_id = %s", (son.id,)
        )
    assert "Папа добавил(а): Чай" in [r["body"] for r in rows]

    await son.post(f"/circles/{family}/items/claim", json={"item_ids": [item["id"]]})
    assert (await _bodies("items_taken"))[mom.id] == "Сын взял в работу: Хлеб"

    r = await son.post(
        f"/circles/{family}/expenses/checkout", json={"purchased": [{"item_id": item["id"]}], "amount": "5"}
    )
    assert r.status_code == 201, r.text
    assert (await _bodies("items_bought"))[mom.id] == "Сын купил: Хлеб"

    members = (await dad.get(f"/circles/{family}/members")).json()
    assert {m["user"]["id"]: m["user"]["gender"] for m in members} == {mom.id: "female", son.id: "male", dad.id: None}
