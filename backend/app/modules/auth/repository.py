from datetime import datetime
from typing import Any

import aiomysql

from app.core.db import execute, fetch_one, fetch_value, insert


async def last_code_created_at(conn: aiomysql.Connection, phone: str, purpose: str) -> datetime | None:
    row = await fetch_one(
        conn,
        "SELECT created_at FROM phone_codes WHERE phone = %s AND purpose = %s ORDER BY id DESC LIMIT 1",
        (phone, purpose),
    )
    return row["created_at"] if row else None


async def insert_code(
    conn: aiomysql.Connection, *, phone: str, purpose: str, code_hash: str, expires_at: datetime, ip: str | None
) -> int:
    return await insert(
        conn,
        "INSERT INTO phone_codes (phone, purpose, code_hash, expires_at, ip_address) VALUES (%s, %s, %s, %s, %s)",
        (phone, purpose, code_hash, expires_at, ip),
    )


async def latest_active_code_for_update(conn: aiomysql.Connection, phone: str, purpose: str) -> dict[str, Any] | None:
    return await fetch_one(
        conn,
        "SELECT id, code_hash, attempts, expires_at FROM phone_codes "
        "WHERE phone = %s AND purpose = %s AND consumed_at IS NULL "
        "ORDER BY id DESC LIMIT 1 FOR UPDATE",
        (phone, purpose),
    )


async def increment_attempts(conn: aiomysql.Connection, code_id: int) -> None:
    await execute(conn, "UPDATE phone_codes SET attempts = attempts + 1 WHERE id = %s", (code_id,))


async def consume_code(conn: aiomysql.Connection, code_id: int) -> None:
    await execute(conn, "UPDATE phone_codes SET consumed_at = NOW(6) WHERE id = %s", (code_id,))


async def insert_refresh_token(
    conn: aiomysql.Connection, *, user_id: int, token_hash: str, expires_at: datetime, device_info: str | None
) -> int:
    return await insert(
        conn,
        "INSERT INTO refresh_tokens (user_id, token_hash, expires_at, device_info) VALUES (%s, %s, %s, %s)",
        (user_id, token_hash, expires_at, device_info),
    )


async def refresh_token_for_update(conn: aiomysql.Connection, token_hash: str) -> dict[str, Any] | None:
    return await fetch_one(
        conn,
        "SELECT id, user_id, expires_at, revoked_at FROM refresh_tokens WHERE token_hash = %s FOR UPDATE",
        (token_hash,),
    )


async def revoke_refresh_token(conn: aiomysql.Connection, token_id: int, replaced_by: int | None = None) -> None:
    await execute(
        conn,
        "UPDATE refresh_tokens SET revoked_at = NOW(6), replaced_by_id = %s WHERE id = %s AND revoked_at IS NULL",
        (replaced_by, token_id),
    )


async def revoke_all_for_user(conn: aiomysql.Connection, user_id: int) -> int:
    return await execute(
        conn, "UPDATE refresh_tokens SET revoked_at = NOW(6) WHERE user_id = %s AND revoked_at IS NULL", (user_id,)
    )


async def codes_sent_last_hour(conn: aiomysql.Connection, phone: str) -> int:
    value = await fetch_value(
        conn,
        "SELECT COUNT(*) FROM phone_codes WHERE phone = %s AND created_at > NOW(6) - INTERVAL 1 HOUR",
        (phone,),
    )
    return int(value or 0)
