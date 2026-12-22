import json
from datetime import datetime
from typing import Any

import aiomysql

from app.core.db import execute, execute_many, fetch_all, fetch_one, fetch_value, placeholders


async def upsert_device(conn: aiomysql.Connection, user_id: int, token: str, platform: str) -> None:
    # A token belongs to one app install; if another account logs in on the same
    # phone, the token moves to that account.
    await execute(
        conn,
        "INSERT INTO device_tokens (user_id, token, platform) VALUES (%s, %s, %s) "
        "ON DUPLICATE KEY UPDATE user_id = VALUES(user_id), platform = VALUES(platform), last_seen_at = NOW(6)",
        (user_id, token, platform),
    )


async def delete_device(conn: aiomysql.Connection, user_id: int, token: str) -> None:
    await execute(conn, "DELETE FROM device_tokens WHERE user_id = %s AND token = %s", (user_id, token))


async def delete_tokens(conn: aiomysql.Connection, tokens: list[str]) -> None:
    if tokens:
        await execute(conn, f"DELETE FROM device_tokens WHERE token IN ({placeholders(tokens)})", tuple(tokens))


async def tokens_for(conn: aiomysql.Connection, user_ids: list[int]) -> dict[int, list[str]]:
    if not user_ids:
        return {}
    rows = await fetch_all(
        conn, f"SELECT user_id, token FROM device_tokens WHERE user_id IN ({placeholders(user_ids)})", tuple(user_ids)
    )
    result: dict[int, list[str]] = {}
    for r in rows:
        result.setdefault(r["user_id"], []).append(r["token"])
    return result


async def enqueue(conn: aiomysql.Connection, rows: list[tuple[int, str, str, str, dict[str, Any] | None]]) -> None:
    await execute_many(
        conn,
        "INSERT INTO notification_outbox (user_id, kind, title, body, data_json) VALUES (%s, %s, %s, %s, %s)",
        [
            (uid, kind, title[:200], body[:500], json.dumps(data) if data else None)
            for uid, kind, title, body, data in rows
        ],
    )


async def pending_collapsed(conn: aiomysql.Connection, user_id: int, collapse_key: str) -> dict[str, Any] | None:
    """A queued push about the same thing that the worker has not picked up yet (locked for merging)."""
    return await fetch_one(
        conn,
        "SELECT id, data_json FROM notification_outbox "
        "WHERE user_id = %s AND collapse_key = %s AND status = 'pending' AND attempts = 0 "
        "ORDER BY id DESC LIMIT 1 FOR UPDATE",
        (user_id, collapse_key),
    )


async def enqueue_collapsible(
    conn: aiomysql.Connection,
    user_id: int,
    kind: str,
    title: str,
    body: str,
    data: dict[str, Any],
    collapse_key: str,
    send_at: datetime,
) -> None:
    await execute(
        conn,
        "INSERT INTO notification_outbox (user_id, kind, title, body, data_json, collapse_key, next_attempt_at) "
        "VALUES (%s, %s, %s, %s, %s, %s, %s)",
        (user_id, kind, title[:200], body[:500], json.dumps(data), collapse_key, send_at),
    )


async def update_pending(
    conn: aiomysql.Connection, outbox_id: int, title: str, body: str, data: dict[str, Any]
) -> None:
    await execute(
        conn,
        "UPDATE notification_outbox SET title = %s, body = %s, data_json = %s WHERE id = %s AND attempts = 0",
        (title[:200], body[:500], json.dumps(data), outbox_id),
    )


async def lease_batch(conn: aiomysql.Connection, limit: int, lease_seconds: int) -> list[dict[str, Any]]:
    """Take a batch of due notifications. SKIP LOCKED lets several workers run side by side.

    The rows are leased (next_attempt_at moved forward) so that if the worker dies
    mid-send, they are retried after the lease instead of being lost.
    """
    rows = await fetch_all(
        conn,
        "SELECT id, user_id, kind, title, body, data_json, collapse_key, attempts FROM notification_outbox "
        "WHERE status = 'pending' AND next_attempt_at <= NOW(6) ORDER BY id LIMIT %s FOR UPDATE SKIP LOCKED",
        (limit,),
    )
    if rows:
        ids = [r["id"] for r in rows]
        await execute(
            conn,
            f"UPDATE notification_outbox SET attempts = attempts + 1, "
            f"next_attempt_at = NOW(6) + INTERVAL %s SECOND WHERE id IN ({placeholders(ids)})",
            (lease_seconds, *ids),
        )
    return rows


async def finish(conn: aiomysql.Connection, outbox_id: int, status: str, error: str | None = None) -> None:
    await execute(
        conn,
        "UPDATE notification_outbox SET status = %s, last_error = %s, "
        "sent_at = IF(%s = 'sent', NOW(6), sent_at) WHERE id = %s",
        (status, error[:500] if error else None, status, outbox_id),
    )


async def retry_later(conn: aiomysql.Connection, outbox_id: int, delay_seconds: int, error: str) -> None:
    await execute(
        conn,
        "UPDATE notification_outbox SET next_attempt_at = NOW(6) + INTERVAL %s SECOND, last_error = %s WHERE id = %s",
        (delay_seconds, error[:500], outbox_id),
    )


async def skip_pending(conn: aiomysql.Connection, user_id: int, key_pattern: str, reason: str) -> int:
    """Drop queued pushes the worker has not picked up yet (e.g. ones waiting for the morning)."""
    return await execute(
        conn,
        "UPDATE notification_outbox SET status = 'skipped', last_error = %s "
        "WHERE user_id = %s AND collapse_key LIKE %s AND status = 'pending' AND attempts = 0",
        (reason, user_id, key_pattern),
    )


async def sent_since(conn: aiomysql.Connection, user_id: int, key_patterns: list[str], since: datetime) -> bool:
    """Did any push with one of these keys reach the person's phones after ``since``?"""
    like = " OR ".join("collapse_key LIKE %s" for _ in key_patterns)
    value = await fetch_value(
        conn,
        f"SELECT 1 FROM notification_outbox WHERE user_id = %s AND status = 'sent' AND ({like}) "
        "AND sent_at > %s LIMIT 1",
        (user_id, *key_patterns, since),
    )
    return value is not None
