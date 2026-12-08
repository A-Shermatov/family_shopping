import pytest
from pymysql.err import OperationalError

from app.core.db import db, execute, fetch_all
from tests.conftest import circle_with_members, make_platform_admin


async def test_regular_user_has_no_access(make_user):
    user = await make_user()
    r = await user.get("/platform-admin/stats")
    assert r.status_code == 403


async def test_block_user_ends_sessions_and_is_audited(make_user):
    admin = await make_user("Админ")
    victim = await make_user("Нарушитель")
    await make_platform_admin(admin)

    r = await admin.post(f"/platform-admin/users/{victim.id}/block", json={"reason": "спам"})
    assert r.status_code == 200
    r = await victim.get("/me")
    assert r.status_code in (401, 403)
    r = await victim.client.post("/auth/login", json={"phone": victim.phone, "password": victim.password})
    assert r.status_code == 403
    assert r.json()["error"]["code"] == "account_blocked"

    r = await admin.get("/platform-admin/audit")
    entry = r.json()["items"][0]
    assert entry["action"] == "user.block"
    assert entry["target_id"] == victim.id
    assert entry["payload"] == {"reason": "спам"}


async def test_audit_log_is_append_only(make_user):
    admin = await make_user()
    await make_platform_admin(admin)
    await admin.patch("/platform-admin/settings", json={"max_circle_members": 40})
    async with db.connection() as conn:
        with pytest.raises(OperationalError):
            await execute(conn, "UPDATE admin_audit_logs SET action = 'x'")
        with pytest.raises(OperationalError):
            await execute(conn, "DELETE FROM admin_audit_logs")
        rows = await fetch_all(conn, "SELECT action FROM admin_audit_logs")
    assert [r["action"] for r in rows] == ["settings.update"]


async def test_members_limit_applies_on_approval(make_user):
    admin = await make_user()
    await make_platform_admin(admin)
    await admin.patch("/platform-admin/settings", json={"max_circle_members": 2})
    owner = await make_user()
    first = await make_user()
    second = await make_user()
    circle_id = await circle_with_members(owner, first)
    code = (await owner.post(f"/circles/{circle_id}/invites", json={})).json()["code"]
    request_id = (await second.post("/circles/join", json={"code": code})).json()["id"]
    r = await owner.post(f"/circles/{circle_id}/join-requests/{request_id}/approve")
    assert r.status_code == 409
    assert r.json()["error"]["code"] == "circle_members_limit"


async def test_transfer_owner_and_stats(make_user):
    admin = await make_user()
    await make_platform_admin(admin)
    owner = await make_user()
    member = await make_user()
    circle_id = await circle_with_members(owner, member)

    r = await admin.post(f"/platform-admin/circles/{circle_id}/transfer-owner", json={"user_id": member.id})
    assert r.status_code == 200
    r = await member.get(f"/circles/{circle_id}")
    assert r.json()["role"] == "owner"

    r = await admin.get("/platform-admin/stats", params={"days": 7})
    stats = r.json()
    assert stats["users_total"] == 3
    assert stats["circles_active"] == 1

    r = await admin.get("/platform-admin/users", params={"q": member.phone[-7:]})
    assert [u["id"] for u in r.json()["items"]] == [member.id]
    assert r.json()["items"][0]["circles_count"] == 1


async def test_broadcast_queues_for_active_users(make_user):
    admin = await make_user()
    await make_platform_admin(admin)
    await make_user()
    r = await admin.post("/platform-admin/broadcasts", json={"title": "Обновление", "body": "Новая версия"})
    assert r.json()["queued"] == 2


async def test_temporary_password_replaces_sms_recovery(make_user):
    admin = await make_user()
    await make_platform_admin(admin)
    user = await make_user("Забыл пароль")

    r = await admin.post(f"/platform-admin/users/{user.id}/temporary-password")
    assert r.status_code == 200
    temp = r.json()["password"]
    assert len(temp) == 10

    r = await user.client.post("/auth/login", json={"phone": user.phone, "password": user.password})
    assert r.status_code == 401
    r = await user.client.post("/auth/login", json={"phone": user.phone, "password": temp})
    assert r.status_code == 200

    r = await admin.get("/platform-admin/audit")
    entry = r.json()["items"][0]
    assert entry["action"] == "user.temporary_password"
    assert entry["payload"] is None  # the password is never logged
