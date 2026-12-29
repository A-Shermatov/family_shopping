from datetime import datetime
from typing import Any

import aiomysql

from app.core.db import execute, fetch_all, fetch_one, fetch_value, insert, placeholders

# --- circles -----------------------------------------------------------------


async def create_circle(
    conn: aiomysql.Connection, name: str, currency: str, owner_id: int, kind: str = "family"
) -> int:
    return await insert(
        conn,
        "INSERT INTO circles (name, kind, currency, owner_id) VALUES (%s, %s, %s, %s)",
        (name, kind, currency, owner_id),
    )


async def personal_circle_id(conn: aiomysql.Connection, user_id: int) -> int | None:
    value = await fetch_value(conn, "SELECT id FROM circles WHERE personal_owner_id = %s", (user_id,))
    return int(value) if value else None


async def get_circle(conn: aiomysql.Connection, circle_id: int, for_update: bool = False) -> dict[str, Any] | None:
    sql = (
        "SELECT id, name, kind, currency, monthly_budget, track_balances, owner_id, is_archived, created_at "
        "FROM circles WHERE id = %s"
    )
    if for_update:
        sql += " FOR UPDATE"
    return await fetch_one(conn, sql, (circle_id,))


async def update_circle(conn: aiomysql.Connection, circle_id: int, fields: dict[str, Any]) -> None:
    allowed = {"name", "kind", "currency", "monthly_budget", "track_balances", "is_archived", "owner_id"}
    cols = [k for k in fields if k in allowed]
    if not cols:
        return
    assignments = ", ".join(f"{c} = %s" for c in cols)
    await execute(conn, f"UPDATE circles SET {assignments} WHERE id = %s", (*[fields[c] for c in cols], circle_id))


async def list_user_circles(conn: aiomysql.Connection, user_id: int) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        "SELECT c.id, c.name, c.kind, c.currency, c.monthly_budget, c.track_balances, c.created_at, "
        "cm.role, cm.can_view_reports, cm.blocked_until, "
        "(SELECT COUNT(*) FROM circle_members x WHERE x.circle_id = c.id) AS members_count, "
        # «новые для вас»: still to buy, added by someone else after I last looked at the list.
        "(SELECT COUNT(*) FROM items i WHERE i.circle_id = c.id AND i.status = 'open' "
        " AND i.source <> 'personal' AND i.created_by <> cm.user_id "
        " AND i.created_at > COALESCE(s.seen_at, cm.joined_at)) AS new_count "
        "FROM circle_members cm JOIN circles c ON c.id = cm.circle_id "
        "LEFT JOIN circle_seen s ON s.user_id = cm.user_id AND s.circle_id = cm.circle_id "
        "WHERE cm.user_id = %s AND c.is_archived = FALSE ORDER BY c.kind = 'personal' DESC, cm.joined_at",
        (user_id,),
    )


async def count_user_circles(conn: aiomysql.Connection, user_id: int) -> int:
    value = await fetch_value(
        conn,
        "SELECT COUNT(*) FROM circle_members cm JOIN circles c ON c.id = cm.circle_id "
        "WHERE cm.user_id = %s AND c.is_archived = FALSE AND c.kind = 'family'",
        (user_id,),
    )
    return int(value or 0)


# --- members -----------------------------------------------------------------


async def add_member(
    conn: aiomysql.Connection, circle_id: int, user_id: int, role: str, can_view_reports: bool = False
) -> None:
    await execute(
        conn,
        "INSERT INTO circle_members (circle_id, user_id, role, can_view_reports) VALUES (%s, %s, %s, %s)",
        (circle_id, user_id, role, can_view_reports),
    )


async def lock_circle(conn: aiomysql.Connection, circle_id: int) -> None:
    """Serialises one-time setup in a circle (e.g. its first income sources)."""
    await fetch_value(conn, "SELECT id FROM circles WHERE id = %s FOR UPDATE", (circle_id,))


async def get_membership(
    conn: aiomysql.Connection, circle_id: int, user_id: int, for_update: bool = False
) -> dict[str, Any] | None:
    sql = (
        "SELECT cm.circle_id, cm.user_id, cm.role, cm.can_view_reports, cm.blocked_until, cm.blocked_reason, "
        "cm.joined_at, c.name AS circle_name, c.kind, c.currency, c.is_archived, c.owner_id "
        "FROM circle_members cm JOIN circles c ON c.id = cm.circle_id "
        "WHERE cm.circle_id = %s AND cm.user_id = %s"
    )
    if for_update:
        sql += " FOR UPDATE"
    return await fetch_one(conn, sql, (circle_id, user_id))


async def members_joined(conn: aiomysql.Connection, circle_id: int) -> list[dict[str, Any]]:
    return await fetch_all(
        conn, "SELECT user_id, joined_at FROM circle_members WHERE circle_id = %s ORDER BY joined_at", (circle_id,)
    )


async def list_members(conn: aiomysql.Connection, circle_id: int) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        "SELECT user_id, role, can_view_reports, blocked_until, blocked_reason, joined_at "
        "FROM circle_members WHERE circle_id = %s "
        "ORDER BY FIELD(role, 'owner', 'admin', 'member'), joined_at",
        (circle_id,),
    )


async def count_members(conn: aiomysql.Connection, circle_id: int) -> int:
    return int(await fetch_value(conn, "SELECT COUNT(*) FROM circle_members WHERE circle_id = %s", (circle_id,)) or 0)


async def active_member_ids(
    conn: aiomysql.Connection, circle_id: int, roles: tuple[str, ...] | None = None
) -> list[int]:
    sql = (
        "SELECT user_id FROM circle_members WHERE circle_id = %s AND (blocked_until IS NULL OR blocked_until <= NOW(6))"
    )
    params: list[Any] = [circle_id]
    if roles:
        sql += f" AND role IN ({placeholders(roles)})"
        params += list(roles)
    return [r["user_id"] for r in await fetch_all(conn, sql, tuple(params))]


async def report_viewer_ids(conn: aiomysql.Connection, circle_id: int) -> list[int]:
    rows = await fetch_all(
        conn,
        "SELECT user_id FROM circle_members WHERE circle_id = %s AND (role = 'owner' OR can_view_reports = TRUE) "
        "AND (blocked_until IS NULL OR blocked_until <= NOW(6))",
        (circle_id,),
    )
    return [r["user_id"] for r in rows]


async def set_role(conn: aiomysql.Connection, circle_id: int, user_id: int, role: str) -> None:
    await execute(
        conn, "UPDATE circle_members SET role = %s WHERE circle_id = %s AND user_id = %s", (role, circle_id, user_id)
    )


async def set_can_view_reports(conn: aiomysql.Connection, circle_id: int, user_id: int, value: bool) -> None:
    await execute(
        conn,
        "UPDATE circle_members SET can_view_reports = %s WHERE circle_id = %s AND user_id = %s",
        (value, circle_id, user_id),
    )


async def set_blocked(
    conn: aiomysql.Connection, circle_id: int, user_id: int, until: datetime | None, reason: str | None
) -> None:
    await execute(
        conn,
        "UPDATE circle_members SET blocked_until = %s, blocked_reason = %s WHERE circle_id = %s AND user_id = %s",
        (until, reason, circle_id, user_id),
    )


async def delete_member(conn: aiomysql.Connection, circle_id: int, user_id: int) -> int:
    return await execute(conn, "DELETE FROM circle_members WHERE circle_id = %s AND user_id = %s", (circle_id, user_id))


async def share_circle(conn: aiomysql.Connection, user_a: int, user_b: int) -> bool:
    value = await fetch_value(
        conn,
        "SELECT 1 FROM circle_members a JOIN circle_members b ON a.circle_id = b.circle_id "
        "WHERE a.user_id = %s AND b.user_id = %s LIMIT 1",
        (user_a, user_b),
    )
    return value is not None


# --- invites -----------------------------------------------------------------


async def create_invite(
    conn: aiomysql.Connection, *, circle_id: int, code: str, created_by: int, expires_at: datetime, max_uses: int | None
) -> int:
    return await insert(
        conn,
        "INSERT INTO circle_invites (circle_id, code, created_by, expires_at, max_uses) VALUES (%s, %s, %s, %s, %s)",
        (circle_id, code, created_by, expires_at, max_uses),
    )


INVITE_COLUMNS = "id, circle_id, code, created_by, expires_at, max_uses, uses_count, revoked_at, created_at"


async def get_invite(conn: aiomysql.Connection, invite_id: int) -> dict[str, Any] | None:
    return await fetch_one(conn, f"SELECT {INVITE_COLUMNS} FROM circle_invites WHERE id = %s", (invite_id,))


async def get_invite_by_code_for_update(conn: aiomysql.Connection, code: str) -> dict[str, Any] | None:
    return await fetch_one(conn, f"SELECT {INVITE_COLUMNS} FROM circle_invites WHERE code = %s FOR UPDATE", (code,))


async def list_active_invites(
    conn: aiomysql.Connection, circle_id: int, created_by: int | None = None
) -> list[dict[str, Any]]:
    sql = (
        f"SELECT {INVITE_COLUMNS} FROM circle_invites WHERE circle_id = %s AND revoked_at IS NULL "
        "AND expires_at > NOW(6) AND (max_uses IS NULL OR uses_count < max_uses)"
    )
    params: list[Any] = [circle_id]
    if created_by is not None:
        sql += " AND created_by = %s"
        params.append(created_by)
    return await fetch_all(conn, sql + " ORDER BY id DESC", tuple(params))


async def revoke_invite(conn: aiomysql.Connection, invite_id: int) -> None:
    await execute(
        conn, "UPDATE circle_invites SET revoked_at = NOW(6) WHERE id = %s AND revoked_at IS NULL", (invite_id,)
    )


async def increment_invite_use(conn: aiomysql.Connection, invite_id: int) -> None:
    await execute(conn, "UPDATE circle_invites SET uses_count = uses_count + 1 WHERE id = %s", (invite_id,))


# --- join requests -----------------------------------------------------------

JOIN_COLUMNS = (
    "jr.id, jr.circle_id, jr.user_id, jr.invite_id, jr.status, jr.decided_by, jr.decided_at, jr.created_at, "
    "c.name AS circle_name"
)


async def create_join_request(conn: aiomysql.Connection, circle_id: int, user_id: int, invite_id: int | None) -> int:
    return await insert(
        conn,
        "INSERT INTO circle_join_requests (circle_id, user_id, invite_id) VALUES (%s, %s, %s)",
        (circle_id, user_id, invite_id),
    )


async def get_join_request(
    conn: aiomysql.Connection, request_id: int, for_update: bool = False
) -> dict[str, Any] | None:
    sql = f"SELECT {JOIN_COLUMNS} FROM circle_join_requests jr JOIN circles c ON c.id = jr.circle_id WHERE jr.id = %s"
    if for_update:
        sql += " FOR UPDATE"
    return await fetch_one(conn, sql, (request_id,))


async def get_pending_request(conn: aiomysql.Connection, circle_id: int, user_id: int) -> dict[str, Any] | None:
    return await fetch_one(
        conn,
        f"SELECT {JOIN_COLUMNS} FROM circle_join_requests jr JOIN circles c ON c.id = jr.circle_id "
        "WHERE jr.circle_id = %s AND jr.user_id = %s AND jr.status = 'pending'",
        (circle_id, user_id),
    )


async def list_join_requests(conn: aiomysql.Connection, circle_id: int, status: str) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        f"SELECT {JOIN_COLUMNS} FROM circle_join_requests jr JOIN circles c ON c.id = jr.circle_id "
        "WHERE jr.circle_id = %s AND jr.status = %s ORDER BY jr.id DESC LIMIT 200",
        (circle_id, status),
    )


async def list_user_join_requests(conn: aiomysql.Connection, user_id: int) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        f"SELECT {JOIN_COLUMNS} FROM circle_join_requests jr JOIN circles c ON c.id = jr.circle_id "
        "WHERE jr.user_id = %s ORDER BY jr.id DESC LIMIT 50",
        (user_id,),
    )


async def set_join_status(conn: aiomysql.Connection, request_id: int, status: str, decided_by: int | None) -> None:
    await execute(
        conn,
        "UPDATE circle_join_requests SET status = %s, decided_by = %s, decided_at = NOW(6) WHERE id = %s",
        (status, decided_by, request_id),
    )


# --- platform admin ----------------------------------------------------------


async def search_circles(
    conn: aiomysql.Connection, *, q: str | None, archived: bool | None, limit: int, offset: int
) -> tuple[list[dict[str, Any]], int]:
    where = ["1 = 1"]
    params: list[Any] = []
    if q:
        where.append("(c.name LIKE %s OR c.id = %s)")
        params += [f"%{q}%", int(q) if q.isdigit() else 0]
    if archived is not None:
        where.append("c.is_archived = %s")
        params.append(archived)
    where_sql = " AND ".join(where)
    total = await fetch_value(conn, f"SELECT COUNT(*) FROM circles c WHERE {where_sql}", tuple(params))
    rows = await fetch_all(
        conn,
        f"SELECT c.id, c.name, c.currency, c.owner_id, c.is_archived, c.created_at, "
        f"(SELECT COUNT(*) FROM circle_members cm WHERE cm.circle_id = c.id) AS members_count "
        f"FROM circles c WHERE {where_sql} ORDER BY c.id DESC LIMIT %s OFFSET %s",
        (*params, limit, offset),
    )
    return rows, int(total or 0)


async def user_memberships(conn: aiomysql.Connection, user_id: int) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        "SELECT c.id, c.name, c.is_archived, cm.role, cm.can_view_reports, cm.blocked_until "
        "FROM circle_members cm JOIN circles c ON c.id = cm.circle_id WHERE cm.user_id = %s ORDER BY c.id",
        (user_id,),
    )


async def membership_counts(conn: aiomysql.Connection, user_ids: list[int]) -> dict[int, int]:
    if not user_ids:
        return {}
    rows = await fetch_all(
        conn,
        f"SELECT user_id, COUNT(*) AS n FROM circle_members WHERE user_id IN ({placeholders(user_ids)}) "
        "GROUP BY user_id",
        tuple(user_ids),
    )
    return {r["user_id"]: int(r["n"]) for r in rows}


async def delete_circle(conn: aiomysql.Connection, circle_id: int) -> int:
    return await execute(conn, "DELETE FROM circles WHERE id = %s", (circle_id,))


async def circles_of_user(conn: aiomysql.Connection, user_id: int) -> list[dict[str, Any]]:
    """Every circle the user owns or belongs to (account deletion), locked."""
    return await fetch_all(
        conn,
        "SELECT c.id, c.kind, c.owner_id, (cm.user_id IS NOT NULL) AS is_member "
        "FROM circles c LEFT JOIN circle_members cm ON cm.circle_id = c.id AND cm.user_id = %s "
        "WHERE c.owner_id = %s OR cm.user_id IS NOT NULL ORDER BY c.id FOR UPDATE",
        (user_id, user_id),
    )


async def heir(conn: aiomysql.Connection, circle_id: int, leaving_user_id: int) -> int | None:
    """Who gets the circle when its owner deletes the account: an admin first, then the earliest member."""
    return await fetch_value(
        conn,
        "SELECT user_id FROM circle_members WHERE circle_id = %s AND user_id <> %s "
        "ORDER BY (blocked_until IS NOT NULL AND blocked_until > NOW(6)), FIELD(role, 'admin', 'member'), joined_at "
        "LIMIT 1",
        (circle_id, leaving_user_id),
    )
