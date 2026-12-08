import json
from datetime import datetime
from typing import Any

import aiomysql

from app.core.db import fetch_all, fetch_one, fetch_value, insert

# --- audit log (append-only; UPDATE/DELETE are rejected by DB triggers) --------


async def write_audit(
    conn: aiomysql.Connection,
    *,
    admin_id: int,
    action: str,
    target_type: str,
    target_id: int | None,
    payload: dict[str, Any] | None,
    ip: str | None,
) -> None:
    await insert(
        conn,
        "INSERT INTO admin_audit_logs (admin_user_id, action, target_type, target_id, payload_json, ip_address) "
        "VALUES (%s, %s, %s, %s, %s, %s)",
        (admin_id, action, target_type, target_id, json.dumps(payload, default=str) if payload else None, ip),
    )


async def list_audit(
    conn: aiomysql.Connection, *, target_type: str | None, limit: int, offset: int
) -> tuple[list[dict[str, Any]], int]:
    where, params = "1 = 1", []
    if target_type:
        where, params = "target_type = %s", [target_type]
    total = await fetch_value(conn, f"SELECT COUNT(*) FROM admin_audit_logs WHERE {where}", tuple(params))
    rows = await fetch_all(
        conn,
        f"SELECT id, admin_user_id, action, target_type, target_id, payload_json, ip_address, created_at "
        f"FROM admin_audit_logs WHERE {where} ORDER BY id DESC LIMIT %s OFFSET %s",
        (*params, limit, offset),
    )
    return rows, int(total or 0)


# --- platform statistics (read model over all modules' tables) ----------------


async def stats(conn: aiomysql.Connection, since: datetime) -> dict[str, Any]:
    row = await fetch_one(
        conn,
        "SELECT "
        " (SELECT COUNT(*) FROM users) AS users_total,"
        " (SELECT COUNT(*) FROM users WHERE created_at >= %s) AS users_new,"
        " (SELECT COUNT(*) FROM users WHERE is_blocked = TRUE) AS users_blocked,"
        " (SELECT COUNT(*) FROM circles WHERE is_archived = FALSE) AS circles_active,"
        " (SELECT COUNT(*) FROM circles WHERE created_at >= %s) AS circles_new,"
        " (SELECT COUNT(*) FROM items WHERE created_at >= %s AND source <> 'unplanned') AS items_created,"
        " (SELECT COUNT(*) FROM items WHERE status = 'purchased' AND purchased_at >= %s) AS items_purchased,"
        " (SELECT COUNT(*) FROM expenses WHERE is_deleted = FALSE AND created_at >= %s) AS expenses_count,"
        " (SELECT COUNT(*) FROM users WHERE last_seen_at >= NOW(6) - INTERVAL 1 DAY) AS dau,"
        " (SELECT COUNT(*) FROM users WHERE last_seen_at >= NOW(6) - INTERVAL 30 DAY) AS mau",
        (since, since, since, since, since),
    )
    return dict(row or {})


async def expenses_by_currency(conn: aiomysql.Connection, since: datetime) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        "SELECT currency, SUM(amount) AS total, COUNT(*) AS count, COUNT(DISTINCT circle_id) AS circles "
        "FROM expenses WHERE is_deleted = FALSE AND created_at >= %s GROUP BY currency ORDER BY total DESC",
        (since,),
    )


async def registrations_by_day(conn: aiomysql.Connection, since: datetime) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        "SELECT DATE(created_at) AS day, COUNT(*) AS count FROM users WHERE created_at >= %s "
        "GROUP BY DATE(created_at) ORDER BY day",
        (since,),
    )
