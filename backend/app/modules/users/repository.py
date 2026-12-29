from typing import Any

import aiomysql

from app.core.db import execute, fetch_all, fetch_one, fetch_value, insert, placeholders

USER_COLUMNS = (
    "id, phone, phone_verified_at, email, name, gender, avatar_url, password_hash, is_platform_admin, "
    "is_blocked, blocked_reason, deleted_at, token_version, theme, last_seen_at, created_at"
)


async def get_by_id(conn: aiomysql.Connection, user_id: int, for_update: bool = False) -> dict[str, Any] | None:
    sql = f"SELECT {USER_COLUMNS} FROM users WHERE id = %s"
    if for_update:
        sql += " FOR UPDATE"
    return await fetch_one(conn, sql, (user_id,))


async def get_by_phone(conn: aiomysql.Connection, phone: str) -> dict[str, Any] | None:
    return await fetch_one(conn, f"SELECT {USER_COLUMNS} FROM users WHERE phone = %s", (phone,))


async def get_many(conn: aiomysql.Connection, user_ids: list[int]) -> list[dict[str, Any]]:
    if not user_ids:
        return []
    return await fetch_all(
        conn,
        f"SELECT id, name, gender, avatar_url, phone, email FROM users WHERE id IN ({placeholders(user_ids)})",
        tuple(user_ids),
    )


async def create(
    conn: aiomysql.Connection,
    *,
    phone: str,
    name: str,
    password_hash: str,
    email: str | None,
    verified: bool = True,
    gender: str | None = None,
) -> int:
    user_id = await insert(
        conn,
        "INSERT INTO users (phone, phone_verified_at, email, name, gender, password_hash) "
        "VALUES (%s, IF(%s, NOW(6), NULL), %s, %s, %s, %s)",
        (phone, verified, email, name, gender, password_hash),
    )
    await execute(conn, "INSERT INTO user_notification_settings (user_id) VALUES (%s)", (user_id,))
    return user_id


async def update_profile(conn: aiomysql.Connection, user_id: int, fields: dict[str, Any]) -> None:
    allowed = {"name", "gender", "email", "avatar_url", "theme"}
    cols = [k for k in fields if k in allowed]
    if not cols:
        return
    assignments = ", ".join(f"{col} = %s" for col in cols)
    await execute(conn, f"UPDATE users SET {assignments} WHERE id = %s", (*[fields[c] for c in cols], user_id))


async def set_password_hash(conn: aiomysql.Connection, user_id: int, password_hash: str) -> None:
    await execute(conn, "UPDATE users SET password_hash = %s WHERE id = %s", (password_hash, user_id))


async def bump_token_version(conn: aiomysql.Connection, user_id: int) -> None:
    await execute(conn, "UPDATE users SET token_version = token_version + 1 WHERE id = %s", (user_id,))


async def touch_last_seen(conn: aiomysql.Connection, user_id: int) -> None:
    await execute(
        conn,
        "UPDATE users SET last_seen_at = NOW(6) "
        "WHERE id = %s AND (last_seen_at IS NULL OR last_seen_at < NOW(6) - INTERVAL 5 MINUTE)",
        (user_id,),
    )


async def set_blocked(conn: aiomysql.Connection, user_id: int, blocked: bool, reason: str | None) -> int:
    return await execute(
        conn,
        "UPDATE users SET is_blocked = %s, blocked_reason = %s WHERE id = %s",
        (blocked, reason if blocked else None, user_id),
    )


async def set_platform_admin(conn: aiomysql.Connection, user_id: int, value: bool) -> int:
    return await execute(conn, "UPDATE users SET is_platform_admin = %s WHERE id = %s", (value, user_id))


# --- aliases -----------------------------------------------------------------


async def get_aliases(conn: aiomysql.Connection, owner_id: int, target_ids: list[int]) -> dict[int, str]:
    if not target_ids:
        return {}
    rows = await fetch_all(
        conn,
        f"SELECT target_user_id, alias FROM user_aliases "
        f"WHERE owner_user_id = %s AND target_user_id IN ({placeholders(target_ids)})",
        (owner_id, *target_ids),
    )
    return {r["target_user_id"]: r["alias"] for r in rows}


async def upsert_alias(conn: aiomysql.Connection, owner_id: int, target_id: int, alias: str) -> None:
    await execute(
        conn,
        "INSERT INTO user_aliases (owner_user_id, target_user_id, alias) VALUES (%s, %s, %s) "
        "ON DUPLICATE KEY UPDATE alias = VALUES(alias)",
        (owner_id, target_id, alias),
    )


async def delete_alias(conn: aiomysql.Connection, owner_id: int, target_id: int) -> None:
    await execute(
        conn, "DELETE FROM user_aliases WHERE owner_user_id = %s AND target_user_id = %s", (owner_id, target_id)
    )


# --- notification settings ---------------------------------------------------

NOTIFICATION_FLAGS = (
    "urgent_items",
    "new_items",
    "items_taken",
    "items_bought",
    "join_requests",
    "weekly_report",
    "quiet_hours",
)


async def get_notification_settings(conn: aiomysql.Connection, user_id: int) -> dict[str, Any]:
    row = await fetch_one(
        conn,
        f"SELECT {', '.join(NOTIFICATION_FLAGS)} FROM user_notification_settings WHERE user_id = %s",
        (user_id,),
    )
    if row is None:
        await execute(conn, "INSERT IGNORE INTO user_notification_settings (user_id) VALUES (%s)", (user_id,))
        return await get_notification_settings(conn, user_id)
    return {k: bool(v) for k, v in row.items()}


async def update_notification_settings(conn: aiomysql.Connection, user_id: int, fields: dict[str, bool]) -> None:
    cols = [k for k in fields if k in NOTIFICATION_FLAGS]
    if not cols:
        return
    await execute(conn, "INSERT IGNORE INTO user_notification_settings (user_id) VALUES (%s)", (user_id,))
    assignments = ", ".join(f"{c} = %s" for c in cols)
    await execute(
        conn,
        f"UPDATE user_notification_settings SET {assignments} WHERE user_id = %s",
        (*[fields[c] for c in cols], user_id),
    )


async def users_with_flag(conn: aiomysql.Connection, user_ids: list[int], flag: str) -> list[int]:
    """Subset of ``user_ids`` that are not blocked and have notification ``flag`` enabled."""
    if flag not in NOTIFICATION_FLAGS:
        raise ValueError(flag)
    if not user_ids:
        return []
    rows = await fetch_all(
        conn,
        f"SELECT u.id FROM users u "
        f"LEFT JOIN user_notification_settings s ON s.user_id = u.id "
        f"WHERE u.id IN ({placeholders(user_ids)}) AND u.is_blocked = FALSE "
        f"AND COALESCE(s.{flag}, TRUE) = TRUE",
        tuple(user_ids),
    )
    return [r["id"] for r in rows]


# --- platform admin queries --------------------------------------------------


async def search(
    conn: aiomysql.Connection, *, q: str | None, status: str | None, limit: int, offset: int
) -> tuple[list[dict[str, Any]], int]:
    where = ["1 = 1"]
    params: list[Any] = []
    if q:
        like = f"%{q}%"
        where.append("(u.name LIKE %s OR u.phone LIKE %s OR u.email LIKE %s OR u.id = %s)")
        params += [like, like, like, int(q) if q.isdigit() else 0]
    if status == "blocked":
        where.append("u.is_blocked = TRUE")
    elif status == "active":
        where.append("u.is_blocked = FALSE")
    elif status == "admins":
        where.append("u.is_platform_admin = TRUE")
    where_sql = " AND ".join(where)
    total = await fetch_value(conn, f"SELECT COUNT(*) FROM users u WHERE {where_sql}", tuple(params))
    rows = await fetch_all(
        conn,
        f"SELECT u.id, u.phone, u.email, u.name, u.gender, u.avatar_url, u.is_platform_admin, u.is_blocked, "
        f"u.blocked_reason, u.last_seen_at, u.created_at "
        f"FROM users u WHERE {where_sql} ORDER BY u.id DESC LIMIT %s OFFSET %s",
        (*params, limit, offset),
    )
    return rows, int(total or 0)


async def active_user_ids(conn: aiomysql.Connection, admins_only: bool = False) -> list[int]:
    sql = "SELECT id FROM users WHERE is_blocked = FALSE"
    if admins_only:
        sql += " AND is_platform_admin = TRUE"
    return [r["id"] for r in await fetch_all(conn, sql)]


DELETED_NAME = "Удалённый пользователь"


async def wipe_account(conn: aiomysql.Connection, user_id: int) -> None:
    """Account deletion: remove everything personal; the bare row stays for shared purchases.

    The phone becomes ``deleted-<id>``, so the number can be registered again.
    """
    for sql in (
        "DELETE FROM refresh_tokens WHERE user_id = %s",
        "DELETE FROM device_tokens WHERE user_id = %s",
        "DELETE FROM notification_outbox WHERE user_id = %s",
        "DELETE FROM user_notification_settings WHERE user_id = %s",
        "DELETE FROM user_aliases WHERE owner_user_id = %s OR target_user_id = %s",
        "DELETE FROM circle_join_requests WHERE user_id = %s",
        "DELETE FROM circle_invites WHERE created_by = %s",
        "DELETE FROM circle_seen WHERE user_id = %s",
        "DELETE FROM quick_buttons WHERE user_id = %s",
        "DELETE FROM recurring_items WHERE created_by = %s AND personal = TRUE",
        "DELETE FROM incomes WHERE user_id = %s",
    ):
        await execute(conn, sql, (user_id,) * sql.count("%s"))
    phone = await fetch_value(conn, "SELECT phone FROM users WHERE id = %s", (user_id,))
    if phone:
        await execute(conn, "DELETE FROM phone_codes WHERE phone = %s", (phone,))
    await execute(
        conn,
        "UPDATE users SET phone = %s, phone_verified_at = NULL, email = NULL, name = %s, gender = NULL, "
        "avatar_url = NULL, password_hash = '!', is_platform_admin = FALSE, is_blocked = TRUE, "
        "blocked_reason = NULL, deleted_at = NOW(6), token_version = token_version + 1, last_seen_at = NULL "
        "WHERE id = %s",
        (f"deleted-{user_id}", DELETED_NAME, user_id),
    )
