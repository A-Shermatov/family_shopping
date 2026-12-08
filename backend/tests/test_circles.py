from datetime import UTC, datetime, timedelta

from tests.conftest import circle_with_members


async def test_create_circle_makes_owner(make_user):
    owner = await make_user("Владелец")
    r = await owner.post("/circles", json={"name": "Семья", "currency": "TJS"})
    assert r.status_code == 201
    circle = r.json()
    assert circle["role"] == "owner"
    assert circle["can_view_reports"] is True
    assert circle["can_manage_requests"] is True
    r = await owner.get("/circles")
    assert [c["id"] for c in r.json()] == [circle["id"]]


async def test_any_member_invites_but_only_owner_or_admin_approves(make_user):
    owner = await make_user("Мама")
    member = await make_user("Брат")
    newcomer = await make_user("Сестра")
    circle_id = await circle_with_members(owner, member)

    # A plain member can create an invite...
    r = await member.post(f"/circles/{circle_id}/invites", json={})
    assert r.status_code == 201
    code = r.json()["code"]

    # ...joining creates a pending request, not a membership.
    r = await newcomer.post("/circles/join", json={"code": code})
    assert r.status_code == 201
    request_id = r.json()["id"]
    assert r.json()["status"] == "pending"
    r = await newcomer.get(f"/circles/{circle_id}/members")
    assert r.status_code == 404

    # The member who invited cannot approve.
    r = await member.post(f"/circles/{circle_id}/join-requests/{request_id}/approve")
    assert r.status_code == 403

    # Promote the member to admin: now they can.
    r = await owner.patch(f"/circles/{circle_id}/members/{member.id}/role", json={"role": "admin"})
    assert r.status_code == 200
    r = await member.post(f"/circles/{circle_id}/join-requests/{request_id}/approve")
    assert r.status_code == 200
    assert r.json()["status"] == "approved"

    r = await newcomer.get(f"/circles/{circle_id}/members")
    assert r.status_code == 200
    assert len(r.json()) == 3


async def test_join_twice_returns_same_pending_request(make_user):
    owner = await make_user()
    newcomer = await make_user()
    circle_id = await circle_with_members(owner)
    code = (await owner.post(f"/circles/{circle_id}/invites", json={})).json()["code"]
    first = (await newcomer.post("/circles/join", json={"code": code})).json()
    second = (await newcomer.post("/circles/join", json={"code": code.replace("-", "").lower()})).json()
    assert first["id"] == second["id"]


async def test_only_owner_removes_or_blocks(make_user):
    owner = await make_user()
    admin = await make_user()
    member = await make_user()
    circle_id = await circle_with_members(owner, admin, member)
    await owner.patch(f"/circles/{circle_id}/members/{admin.id}/role", json={"role": "admin"})

    until = (datetime.now(UTC) + timedelta(days=3)).isoformat()
    r = await admin.post(f"/circles/{circle_id}/members/{member.id}/block", json={"until": until})
    assert r.status_code == 403
    r = await admin.delete(f"/circles/{circle_id}/members/{member.id}")
    assert r.status_code == 403

    r = await owner.post(f"/circles/{circle_id}/members/{member.id}/block", json={"until": until, "reason": "Пауза"})
    assert r.status_code == 200
    r = await member.get(f"/circles/{circle_id}/items")
    assert r.status_code == 403
    assert r.json()["error"]["code"] == "member_blocked"

    r = await owner.delete(f"/circles/{circle_id}/members/{member.id}/block")
    assert r.status_code == 200
    r = await member.get(f"/circles/{circle_id}/items")
    assert r.status_code == 200

    r = await owner.delete(f"/circles/{circle_id}/members/{member.id}")
    assert r.status_code == 200
    r = await member.get(f"/circles/{circle_id}/items")
    assert r.status_code == 404


async def test_block_must_be_in_future(make_user):
    owner = await make_user()
    member = await make_user()
    circle_id = await circle_with_members(owner, member)
    past = (datetime.now(UTC) - timedelta(hours=1)).isoformat()
    r = await owner.post(f"/circles/{circle_id}/members/{member.id}/block", json={"until": past})
    assert r.status_code == 400


async def test_blocking_returns_their_items_to_the_pool(make_user):
    owner = await make_user()
    member = await make_user()
    circle_id = await circle_with_members(owner, member)
    item = (await owner.post(f"/circles/{circle_id}/items", json={"title": "Молоко"})).json()
    r = await member.post(f"/circles/{circle_id}/items/claim", json={"item_ids": [item["id"]]})
    assert len(r.json()["claimed"]) == 1

    until = (datetime.now(UTC) + timedelta(days=1)).isoformat()
    await owner.post(f"/circles/{circle_id}/members/{member.id}/block", json={"until": until})
    r = await owner.get(f"/circles/{circle_id}/items/{item['id']}")
    assert r.json()["status"] == "open"
    assert r.json()["assignee"] is None


async def test_aliases_are_personal(make_user):
    me = await make_user("Алишер")
    dad = await make_user("Рустам")
    sister = await make_user("Мадина")
    circle_id = await circle_with_members(me, dad, sister)

    r = await me.put(f"/users/{dad.id}/alias", json={"alias": "Папа"})
    assert r.status_code == 200

    members = {m["user"]["id"]: m["user"] for m in (await me.get(f"/circles/{circle_id}/members")).json()}
    assert members[dad.id]["display_name"] == "Папа"
    assert members[dad.id]["name"] == "Рустам"
    assert members[me.id]["display_name"] == "Вы"

    # Sister did not set an alias: she sees the profile name.
    members = {m["user"]["id"]: m["user"] for m in (await sister.get(f"/circles/{circle_id}/members")).json()}
    assert members[dad.id]["display_name"] == "Рустам"


async def test_alias_needs_shared_circle(make_user):
    me = await make_user()
    stranger = await make_user()
    r = await me.put(f"/users/{stranger.id}/alias", json={"alias": "Брат"})
    assert r.status_code == 404


async def test_owner_cannot_leave_without_transfer(make_user):
    owner = await make_user()
    member = await make_user()
    circle_id = await circle_with_members(owner, member)
    r = await owner.post(f"/circles/{circle_id}/leave")
    assert r.status_code == 409
    r = await owner.post(f"/circles/{circle_id}/transfer-ownership", json={"user_id": member.id})
    assert r.status_code == 200
    r = await owner.post(f"/circles/{circle_id}/leave")
    assert r.status_code == 200
    r = await member.get(f"/circles/{circle_id}")
    assert r.json()["role"] == "owner"
